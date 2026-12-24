module GroupClasses
  # A class that ended with fewer students than it needs, because the check that would have cancelled it never ran: the
  # server's jobs were off from the check's time until the class started (MinimumCheck; M164). Nobody knows whether it was held, so nobody is charged (Settle) until staff asked the coach. It stays on the
  # admin panel's Unpaid page until then. Holds run out meanwhile as they do; a card is then asked afresh.
  module WasHeld
    # The classes to ask about, soonest first.
    # shortcut: every ended class not charged for yet is read, which is a handful; look in SQL if it ever grows.
    def self.to_ask(now)
      return [] unless Payments.on?

      GroupClass.where(status: "open", settled_at: nil, said_held: nil, ends_at: ..now)
                .includes(:shown_places, coach_profile: :user).order(:starts_at, :id).select { unknown?(_1) }
    end

    # Weather that stopped it partway says that it was held. One nobody pays for has nothing to ask about,
    # also when the coach has said already that they didn't come.
    def self.unknown?(group_class)
      group_class.status == "open" && group_class.said_held.nil? && group_class.weather_stopped_at.nil? &&
        !group_class.runs_with_any? && group_class.shown_places.any? { !_1.missed_by_coach? } && group_class.counted < group_class.min_students
    end

    ASK_FIRST = "Ask the coach whether this class was held, and mark it on the Unpaid page. Then decide.".freeze

    # Whether nobody is charged for it until staff answer, so nothing about its money can be decided either
    # (Disagreements::Decide).
    def self.waits?(group_class) = Payments.on? && group_class.settled_at.nil? && unknown?(group_class)

    # What the coach said. Held: its students are charged by the next run, as for any class. Not held: it is cancelled as
    # the check would have, free for everybody, and they and the coach are told. Raises Admin::Refused.
    def self.answer(group_class, held:, by:, now:)
      Payments::Unpaid.approver!(by)
      CoachLock.with(group_class.coach_profile) do
        group_class.reload
        raise Admin::Refused, "That class has been answered already." unless group_class.ends_at <= now && unknown?(group_class)

        window = group_class.window_check_ahead?
        missed = { night_checked_at: group_class.night_checked_at || now, window_checked_at: (now if window) }.compact
        group_class.update!(said_held: held, said_held_at: now, said_held_by: by, **missed)
        MinimumCheck.cancel(group_class, now, window: window) unless held
      end
      group_class
    end
  end
end
