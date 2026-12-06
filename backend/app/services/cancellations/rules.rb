module Cancellations
  # Who is charged, what goes back and whether the coach gets a penalty point when a lesson is
  # cancelled (spec: "Cancellations", "Charging and credits", "Weather", "Coach holidays" and
  # "Coach journeys: rules decided 6 Dec 2026"). The one place these rules live.
  module Rules
    # What a cancellation decides. Credit back is in minutes (60 = 1 credit), on top of reserved
    # credits returned; penalty_reason is a PenaltyPoint reason or nil.
    Decision = Data.define(:reason, :inside_window, :within_24_hours, :charged, :reserved_credits_returned,
                           :credit_back_minutes, :penalty_reason)

    # kind => the Cancellation reason it records.
    KINDS = {
      "coach_other" => "coach",
      "coach_weather" => "weather",
      "coach_student_asked" => "student",
      "coach_holiday" => "coach_holiday",
      "week_skipped" => "week_skipped",
      "another_booking_accepted" => "another_booking_accepted",
      "no_answer_from_coach" => "no_answer_from_coach"
    }.freeze

    PENALTY_HOURS = 24

    # now: when the cancellation happens. set_at: when a holiday was set (the 24-hour rule counts from
    # then); for every other kind it is now.
    def self.decide(lesson:, kind:, now:, set_at: now)
      reason = KINDS.fetch(kind) { raise Requests::Refused.new("invalid_reason", "That isn't a reason a lesson can be cancelled for.") }
      inside_window = lesson.starts_at - now < lesson.cancellation_window_hours.hours
      within_24_hours = lesson.starts_at - set_at < PENALTY_HOURS.hours
      charged = charged?(reason: reason, inside_window: inside_window)

      Decision.new(reason: reason, inside_window: inside_window, within_24_hours: within_24_hours, charged: charged,
                   reserved_credits_returned: !charged,
                   credit_back_minutes: credit_back_minutes(reason: reason, inside_window: inside_window,
                                                            lesson_minutes: lesson.duration_minutes),
                   penalty_reason: penalty_reason(kind, within_24_hours))
    end

    # The student is charged when they cancel (the coach cancelling because the student asked counts),
    # when the coach cancels for weather, and for a coach-set student holiday inside the window.
    # Everything else is cancelled free: holds released, reserved credits returned.
    def self.charged?(reason:, inside_window:)
      %w[student weather].include?(reason) || (reason == "student_holiday" && inside_window)
    end

    # The credit given back for a charged cancellation, before any waiver: weather gives the lesson's
    # length back; a student cancellation before the window gives the lesson back; nothing else does.
    def self.credit_back_minutes(reason:, inside_window:, lesson_minutes:)
      case reason
      when "weather" then lesson_minutes
      when "student" then inside_window ? 0 : lesson_minutes
      else 0
      end
    end

    def self.penalty_reason(kind, within_24_hours)
      return unless within_24_hours

      case kind
      when "coach_other" then "cancelled_within_24_hours"
      when "coach_holiday" then "holiday_within_24_hours"
      end
    end
    private_class_method :penalty_reason
  end
end
