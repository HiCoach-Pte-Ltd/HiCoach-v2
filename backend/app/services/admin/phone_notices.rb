module Admin
  # The words of the "Phone notices" section on a coach's and a student's page
  # (admin/shared/_phone_notices): the person's phones and their last pushes (PushMessage).
  module PhoneNotices
    SHOWN = 50

    OUTCOMES = {
      "sent" => "Sent",
      "recorded_only" => "Recorded only: this server has no Firebase project yet, so nothing was sent",
      "failed" => "Failed"
    }.freeze

    def self.platform(phone) = phone.platform == "ios" ? "iPhone" : "Android"

    def self.outcome(push) = OUTCOMES.fetch(push.outcome)

    # One thing waiting on the person's answer: what it is, when it was last reminded (nil: not yet)
    # and when its next reminder goes (nil: none before the lesson starts or it can't be answered).
    Waiting = Data.define(:label, :reminded_at, :next_at)

    # Everything waiting on the person's answer that gets reminders (Reminders::Waiting), the soonest
    # first. A coach's snooze holds the next reminder until it ends: what Reminders::Schedule gives at
    # that moment.
    def self.waiting(user, now:)
      # shortcut: reads everyone's waiting things and keeps this person's; give Reminders::Waiting a
      # filter by person if the admin page gets slow.
      things = Reminders::Waiting.new(now: now).things.select { _1.user_id == user.id }.sort_by { [ _1.soonest_at, _1.made_at ] }
      rows = Reminder.where(user: user, record_id: things.map(&:record_id)).index_by { [ _1.kind, _1.record_id, _1.user_id ] }
      snoozed_until = user.coach_profile&.requests_snoozed_until
      things.map do |thing|
        row = rows[thing.key]
        from = thing.coach? && snoozed_until && snoozed_until > now ? snoozed_until : now
        at = Reminders::Schedule.next_at(thing, last_at: row&.reminded_at, now: from)
        # updated_at: when the last push went; reminded_at is the moment of the schedule it was for.
        Waiting.new(label: Reminders::Words.label(thing, user).upcase_first, reminded_at: row&.updated_at, next_at: at)
      end
    end
  end
end
