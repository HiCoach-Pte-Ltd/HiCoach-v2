module Reminders
  # One run of the reminder schedule (LapseRequestsJob, every minute): what is due now, and one push
  # for each person it is due to, covering all of it.
  #
  # A coach's snooze (coach_profiles.requests_snoozed_until, set on any of their devices) holds their
  # reminders until it ends; what fell due meanwhile is made up then, as after a sleeping server.
  #
  # Two runs at once (Cloud Run can start two servers) send once: each person's due things are
  # claimed in one transaction, each row moved on only from the time this run read (or created only
  # when this run read none), and a run that loses any claim sends that person nothing. A login that
  # is both a coach and a parent gets one push for each side.
  class Run
    # A row this old belongs to a thing that stopped waiting: anything still waiting is reminded at
    # least once a day.
    KEEP = 7.days

    # Due to one person on one side: the things, and when each was last reminded as this run read it.
    Due = Data.define(:user_id, :things, :last)

    def initialize(now:)
      @now = now
    end

    # The Dues it sent.
    def call
      return [] if Import::V1::Quiet.on?

      Reminder.where(reminded_at: ...@now - KEEP).delete_all
      deliver(plan)
    end

    # What is due now, read and not yet claimed.
    def plan
      things = Waiting.new(now: @now).things
      return [] if things.empty?

      last = Reminder.where(record_id: things.map(&:record_id).uniq).to_h { [ [ _1.kind, _1.record_id, _1.user_id ], _1.reminded_at ] }
      snoozed = CoachProfile.where("requests_snoozed_until > ?", @now).pluck(:user_id).to_set
      due = things.reject { _1.coach? && snoozed.include?(_1.user_id) }
                  .select { Schedule.due?(_1, last_at: last[_1.key], now: @now) }
      due.group_by { [ _1.user_id, _1.coach? ] }.map do |(user_id, _), list|
        Due.new(user_id: user_id, things: list, last: list.to_h { [ _1.key, last[_1.key] ] })
      end
    end

    # Claims and sends each Due; returns those sent.
    def deliver(plan)
      plan.select do |due|
        next false unless claim(due)

        user = User.find(due.user_id)
        Push.send_reminder(user, Words.message(due.things, user))
        true
      end
    end

    private

    def claim(due)
      claimed = false
      Reminder.transaction(requires_new: true) do
        claimed = due.things.sort_by(&:key).all? { claim_one(_1, due.last[_1.key]) }
        raise ActiveRecord::Rollback unless claimed
      end
      claimed
    end

    def claim_one(thing, read_at)
      kind, record_id, user_id = thing.key
      if read_at
        Reminder.where(kind: kind, record_id: record_id, user_id: user_id, reminded_at: read_at)
                .update_all(reminded_at: @now, updated_at: @now) == 1
      else
        Reminder.insert({ kind: kind, record_id: record_id, user_id: user_id, reminded_at: @now, created_at: @now, updated_at: @now },
                        unique_by: %i[kind record_id user_id]).rows.any?
      end
    end
  end
end
