module Reminders
  # One run of the reminder schedule (LapseRequestsJob, every minute): what is due now, and one push
  # for each person it is due to, covering all of it.
  #
  # A coach's snooze (coach_profiles.requests_snoozed_until, set on any of their devices) holds their
  # reminders until it ends; what fell due meanwhile is made up then, as after a sleeping server.
  #
  # reminders.reminded_at keeps the moment of the schedule last reminded for (Schedule.due_moment), not
  # when the run sent it, so the next moment is never pushed back by the seconds a run takes;
  # updated_at is when it went.
  #
  # Two runs at once (Cloud Run can start two servers) send once: each person's due things are
  # claimed in one transaction, each row moved on only from the moment this run read (or created only
  # when this run read none), and a run that loses any claim sends that person nothing. A login that
  # is both a coach and a parent gets one push for each side. A fault with one person is logged (their
  # id, the error's class) and the run goes on to the next.
  class Run
    # A row this old belongs to a thing that stopped waiting: anything still waiting is reminded at
    # least once a day.
    KEEP = 7.days

    # Due to one person on one side: the things, the moment each was last reminded for as this run read
    # it, and the moment each is reminded for now (both by Thing#key).
    Due = Data.define(:user_id, :things, :last, :moments)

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
      due = things.reject { _1.coach? && snoozed.include?(_1.user_id) }.filter_map do |thing|
        moment = due_moment(thing, last[thing.key])
        [ thing, moment ] if moment
      end
      due.group_by { |thing, _| [ thing.user_id, thing.coach? ] }.map do |(user_id, _), pairs|
        list = pairs.map(&:first)
        Due.new(user_id: user_id, things: list, last: list.to_h { [ _1.key, last[_1.key] ] },
                moments: pairs.to_h { |thing, moment| [ thing.key, moment ] })
      end
    end

    # Writes the words, then claims and sends each Due; returns those sent. The words are written
    # before the claim, so a thing whose words fail isn't marked reminded without a push.
    def deliver(plan)
      plan.select do |due|
        user = User.find(due.user_id)
        Words.message(due.things, user)
        next false unless claim(due)

        Push.send_reminder(user, due.things)
        true
      rescue StandardError => e
        Rails.logger.error("Reminder for user #{due.user_id} not sent: #{e.class}")
        false
      end
    end

    private

    def due_moment(thing, last_at)
      Schedule.due_moment(thing, last_at: last_at, now: @now)
    rescue StandardError => e
      Rails.logger.error("Reminder skipped for #{thing.kind} #{thing.record_id}: #{e.class}")
      nil
    end

    def claim(due)
      claimed = false
      Reminder.transaction(requires_new: true) do
        claimed = due.things.sort_by(&:key).all? { claim_one(_1, due.last[_1.key], due.moments.fetch(_1.key)) }
        raise ActiveRecord::Rollback unless claimed
      end
      claimed
    end

    def claim_one(thing, read_at, moment)
      kind, record_id, user_id = thing.key
      if read_at
        Reminder.where(kind: kind, record_id: record_id, user_id: user_id, reminded_at: read_at)
                .update_all(reminded_at: moment, updated_at: @now) == 1
      else
        Reminder.insert({ kind: kind, record_id: record_id, user_id: user_id, reminded_at: moment, created_at: @now, updated_at: @now },
                        unique_by: %i[kind record_id user_id]).rows.any?
      end
    end
  end
end
