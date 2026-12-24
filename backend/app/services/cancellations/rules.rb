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
      # The student (or the parent who pays) cancels on their own pages (Lessons::CancelByStudent).
      "student" => "student",
      # A lesson inside a holiday the student set (StudentHolidays::Set): the student's cancellation,
      # so free before the window closes and charged inside it.
      "student_holiday" => "student_holiday",
      # A lesson link the student has not accepted, taken back: nothing was agreed, so nothing follows.
      "link_withdrawn" => "coach",
      # The student declined a lesson link (LessonLinks::Decline): nothing was agreed, so nothing follows.
      "link_declined" => "link_declined",
      "coach_holiday" => "coach_holiday",
      # The student reported that the coach didn't show up, and the coach agreed or didn't answer
      # (NoShows::Answer): never charged, and no penalty point.
      "coach_no_show" => "coach_no_show",
      "week_skipped" => "week_skipped",
      "another_booking_accepted" => "another_booking_accepted",
      "no_answer_from_coach" => "no_answer_from_coach",
      # The student takes back a booking the coach hasn't answered (Requests::TakeBack): always free.
      "request_withdrawn" => "request_withdrawn",
      # A lesson link no one confirmed by the lesson's end (spec, "When links close").
      "no_answer_from_student" => "no_answer_from_student"
    }.freeze

    # A lesson still waiting for the student (a lesson link, or a week of a weekly lesson sent as one:
    # Series::WeekAsLink) was never agreed. Cancelled with a weekly lesson's later weeks, it closes as
    # a link the student declined or the coach took back: never charged, and no penalty point. A coach's holiday over
    # it keeps its own reason, and gives no point for it either.
    UNAGREED = { "student" => "link_declined", "student_holiday" => "link_declined", "coach_other" => "link_withdrawn",
                 "coach_weather" => "link_withdrawn", "coach_student_asked" => "link_withdrawn" }.freeze

    PENALTY_HOURS = 24
    # A coach can cancel for weather only from this long before the lesson starts (spec, 7 Dec 2026).
    WEATHER_HOURS_BEFORE = 2

    # No point while the coach is still asked whether to teach a lesson whose payment can't be held (LostHold): "Call it
    # off" is free then, so Cancel, a skipped week and a holiday over it are too. After "Teach it" they promised to come.
    #
    # now: when the cancellation happens. set_at: when a holiday was set (the 24-hour rule counts from
    # then); for every other kind it is now.
    def self.decide(lesson:, kind:, now:, set_at: now)
      agreed = lesson.status != "waiting_for_student"
      kind = UNAGREED.fetch(kind, kind) unless agreed
      reason = KINDS.fetch(kind) { raise Requests::Refused.new("invalid_reason", Copy.refusal("invalid_reason")) }
      inside_window = now > lesson.cancellation_window_closes_at
      within_24_hours = lesson.starts_at - set_at < PENALTY_HOURS.hours
      free = free?(lesson)
      charged = charged?(reason: reason, inside_window: inside_window, free: free)

      Decision.new(reason: reason, inside_window: inside_window, within_24_hours: within_24_hours, charged: charged,
                   reserved_credits_returned: !charged,
                   credit_back_minutes: credit_back_minutes(reason: reason, lesson_minutes: lesson.duration_minutes, free: free),
                   penalty_reason: (penalty_reason(kind, within_24_hours).then { _1 unless _1 && still_asked?(lesson) } if agreed))
    end

    # A lesson whose price is S$0 stays free: never charged, no credit back, nothing to waive (spec,
    # 7 Dec 2026).
    def self.free?(lesson)
      lesson.price_cents.zero?
    end

    # Whether a coach can cancel this lesson for weather now: only from 2 hours before it starts.
    def self.weather_open?(lesson, now:)
      lesson.starts_at - now <= WEATHER_HOURS_BEFORE.hours
    end

    # The student is charged when the coach cancels for weather, and when the student cancels inside
    # the coach's cancellation window (the coach cancelling because the student asked counts, and so
    # does a coach-set student holiday). A cancellation before the window is free since 7 Dec 2026, like
    # everything else: holds released, reserved credits returned. A free lesson is never charged.
    def self.charged?(reason:, inside_window:, free: false)
      return false if free

      reason == "weather" || (inside_window && LATE_REASONS.include?(reason))
    end

    LATE_REASONS = %w[student student_holiday].freeze

    # The same rule for a query: the cancellations that are charged unless their lesson is free.
    def self.chargeable
      Cancellation.where(reason: "weather").or(Cancellation.where(inside_window: true, reason: LATE_REASONS))
    end

    # The credit given back for a charged cancellation, before any waiver: weather gives the lesson's
    # length back; nothing else does (a free lesson gets nothing back).
    def self.credit_back_minutes(reason:, lesson_minutes:, free: false)
      reason == "weather" && !free ? lesson_minutes : 0
    end

    # The penalty point for a group class the coach cancels, a PenaltyPoint reason or nil. A class
    # follows the lesson rules (spec, "Leaving and cancelling a class", 8 Dec 2026): one point for
    # the class when it is less than 24 hours away, counted from set_at (now, or when the holiday was
    # set), and the coach cancelled it for another reason than the weather or set a holiday over it.
    # A class nobody is in gives none, as a lesson link nobody accepted gives none.
    def self.class_penalty_reason(group_class, kind:, joined:, set_at:)
      return if joined.zero?

      penalty_reason(kind, group_class.starts_at - set_at < PENALTY_HOURS.hours)
    end

    def self.still_asked?(lesson) = LostHold.answerable.exists?(lesson_id: lesson.id)
    private_class_method :still_asked?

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
