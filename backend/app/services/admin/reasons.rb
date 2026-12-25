module Admin
  # The records' own words for a reason or a state ("no_answer_from_coach"), as HiCoach's staff read them.
  module Reasons
    # Why a lesson or class was cancelled (Cancellation::REASONS, GroupClass::CANCEL_REASONS), after "Cancelled".
    # student: the student cancelled, or the coach did because the student asked (Cancellations::Rules).
    CANCELLED = {
      "student" => "at the student's request", "coach" => "by the coach", "weather" => "for weather",
      "coach_no_show" => "the coach didn't show up",
      "no_answer_from_coach" => "the coach didn't answer in time", "no_answer_from_student" => "the student didn't answer in time",
      "failed_hold" => "the money couldn't be held on the card", "series_cancelled" => "the weekly lesson ended, as its card kept failing",
      "student_holiday" => "the student's holiday", "coach_holiday" => "the coach's holiday", "holiday" => "the coach's holiday",
      "another_booking_accepted" => "another booking took the time", "week_skipped" => "that week was skipped",
      "request_withdrawn" => "the student took the request back", "link_declined" => "the student declined the lesson link",
      "account_switched_off" => "an account was switched off",
      "too_few" => "too few students", "starter" => "the student who started it cancelled",
      "starter_card" => "the payment for the student who started it couldn't be held"
    }.freeze

    # Why the money couldn't be held, when it wasn't the card (Cancellation#detail).
    NOT_HELD = { Cancellation::OUT_OF_REACH => "Airwallex couldn't be reached",
                 Cancellation::NOT_APPROVED => "the payment wasn't approved with the bank in time",
                 Cancellation::APPROVAL_SHUT => "the payment couldn't be approved while HiCoach was closed" }.freeze

    # How a lesson came to be (Lesson::CREATED_VIA), after "Lesson made".
    MADE = {
      "student_booking" => "booked by the student", "chat_card" => "from a card in the chat", "payment_link" => "from a lesson link",
      "series" => "a week of the weekly lesson", "skipped_week" => "in place of a skipped week", "coach_confirmed" => "booked by the coach"
    }.freeze

    # The states a lesson or class has that don't read as they are.
    STATES = { "class_made" => "Became a group class", "taken" => "Another booking took the time" }.freeze

    # "at the student's request: Feeling unwell"; "" for a class from before reasons were kept.
    def self.cancelled(reason, detail = nil)
      [ CANCELLED[reason], NOT_HELD[detail] || Copy.cancel_detail(reason, detail) ].compact.join(": ")
    end

    # Why a lesson isn't given, as a sentence's end: "cancelled by the coach", "the coach didn't show up", "declined by the coach".
    def self.called_off(lesson)
      why = cancelled(lesson.cancellation&.reason)
      return "declined by the coach" if why.empty?

      why.start_with?("by ", "at ", "for ") ? "cancelled #{why}" : why
    end

    # "Waiting for coach", "Cancelled"
    def self.state(record) = STATES.fetch(record.status) { record.status.tr("_", " ").capitalize }

    # A class stays "open" in the records after it is over (GroupClasses::Settle), so its time says where it stands.
    def self.class_state(group_class, now)
      return state(group_class) if group_class.status != "open" || group_class.starts_at > now
      return "Stopped by weather" if group_class.weather_stopped_at

      group_class.ends_at > now ? "Under way" : "Ended"
    end

    # ", Airwallex says: insufficient funds", or nothing when it gave no reason. A foreign card is HiCoach's own no.
    def self.airwallex_says(code)
      return ", not issued in Singapore, so HiCoach doesn't take it" if code == Payments::Sync::NOT_SINGAPORE

      ", Airwallex says: #{code.tr('_', ' ')}" if code.present?
    end

    # Why a charge isn't paid: the payer's own words for it (UnpaidCharge#why), and for a card that was
    # declined Airwallex's word too, which staff can look up there.
    def self.unpaid(charge)
      return "not charged while the account was switched off" if charge.reason == SwitchedOff::REASON
      return "the bank wanted the payer to approve the payment" if charge.reason == "needs_approval"

      words = charge.why.sub(/\Ayour /, "the ")
      declined = charge.why == UnpaidCharge::DECLINED && charge.reason != "declined"
      declined ? "#{words}#{airwallex_says(charge.reason)}" : words
    end
  end
end
