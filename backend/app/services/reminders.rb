# The reminders for things waiting on an answer (slice 8, piece 6; spec, "Notifications (Decided)" and
# "Slice 8's choices"). Every minute LapseRequestsJob runs Reminders::Run after the lapses: it reads
# what waits now (Reminders::Waiting), asks Schedule which of it is due, and sends each person one push
# for everything due to them (Reminders::Words), through Push like any notice. A thing answered a
# second before the run isn't waiting any more, so it isn't reminded.
#
# Schedule is a pure function of the thing, when it was last reminded and the time, so each boundary
# can be tested on its own.
module Reminders
  # One thing waiting on one person's answer.
  #   kind       coach: booking, series, reschedule, weather, no_show, lost_hold, late_cancel;
  #              student: link (a lesson link to accept), move (the coach's request to move a lesson)
  #   record     what it is (Lesson, RecurringSeries, RescheduleRequest, StudentWeatherReport,
  #              NoShowReport, LostHold, GroupClassPlace, LessonLink)
  #   user_id    who is reminded
  #   made_at    when it was asked: the first notice went then, and the 4 hours count from it
  #   lesson_at  the start of the lesson it is about, the soonest still to come; nil for a no-show report
  #   stop_at    no reminder from then on: the lesson's start (it can't be answered after), a weather
  #              report's lesson end, a no-show report's answer deadline
  Thing = Data.define(:kind, :record, :user_id, :made_at, :lesson_at, :stop_at) do
    def self.coach_kinds = %w[booking series reschedule weather no_show lost_hold late_cancel]

    def coach? = Thing.coach_kinds.include?(kind)
    def weather? = kind == "weather"
    def record_id = record.id
    def key = [ kind, record_id, user_id ]

    # When a reminder about it stops being useful: when it can't be answered any more. A request runs out by its own
    # deadline (answer_by), which can come before the lesson.
    def runs_out_at = [ stop_at, (record.answer_by if record.respond_to?(:answer_by)) ].compact.min

    # What "the soonest" means when several are due together.
    def soonest_at = lesson_at || stop_at
  end

  # When reminders are due (spec): every 4 hours from the request for 3 days and once a day after that, between
  # 8 am and 10 pm; 24 hours and 3 hours before the lesson; every 30 minutes in the last 3 hours, at any hour; a weather report every
  # 10 minutes until the lesson ends. A moment that falls between 10 pm and 8 am waits until 8 am (or the
  # last 3 hours, if they start sooner). No two moments reminded about one thing are within 30 minutes
  # of each other (10 for a weather report), the first notice included. A moment missed while the server
  # slept (or while the coach snoozed) is made up at its next run, while that is still before the next
  # moment and the lesson: the latest moment passed is the one sent, so a sleep across several moments
  # gives one reminder, not one for each. Such a late one can be followed by the next moment sooner than
  # 30 minutes after it went.
  module Schedule
    EVERY = 4.hours
    # Then once a day (Joshua, 21 Dec 2026).
    OFTEN_FOR = 3.days
    THEN_EVERY = 1.day
    BEFORE = 24.hours
    LAST_HOURS = 3.hours
    LAST_EVERY = 30.minutes
    WEATHER_EVERY = 10.minutes
    # 8:00 am up to 10:00 pm, Singapore time. A moment at 10:00 pm exactly waits until 8:00 am.
    DAY_HOURS = (8...22)

    # The moment of thing's schedule that a reminder goes for at now, or nil when none is due.
    # last_at: the moment it was last reminded for (Reminder#reminded_at), or nil.
    def self.due_moment(thing, last_at:, now:)
      at, moment = upcoming(thing, last_at, now)
      moment if at == now
    end

    def self.due?(thing, last_at:, now:) = due_moment(thing, last_at: last_at, now: now).present?

    # When the next reminder about thing goes: now when one is due, else a later time, or nil when none
    # will before it stops (or the lesson starts).
    def self.next_at(thing, last_at:, now:) = upcoming(thing, last_at, now)&.first

    # [when the next reminder goes, the moment it is for], or nil. The gap is counted between moments,
    # not from when a run happened to send one, so a run a few seconds past the minute keeps the cadence.
    def self.upcoming(thing, last_at, now)
      return if now >= thing.stop_at

      from = [ last_at, thing.made_at ].compact.max + (thing.weather? ? WEATHER_EVERY : LAST_EVERY)
      found = moments(thing, [ from, now - 1.day ].max, now + 1.day)
      passed = found.select { _1 <= now }.max
      ([ passed ].compact + found.select { _1 > now }).map { [ goes_at(thing, [ _1, now ].max), _1 ] }
                                                     .select { _1.first < thing.stop_at }.min_by(&:first)
    end

    # Every moment of thing's schedule from from to to, before it stops.
    def self.moments(thing, from, to)
      return every(thing.made_at, WEATHER_EVERY, from, to).select { _1 < thing.stop_at } if thing.weather?

      slower = thing.made_at + OFTEN_FOR
      found = every(thing.made_at, EVERY, from, [ to, slower ].min) + every(slower, THEN_EVERY, from, to)
      if (lesson = thing.lesson_at)
        last_hours = lesson - LAST_HOURS
        found = found.select { _1 < last_hours } + [ lesson - BEFORE ] + (0...6).map { last_hours + LAST_EVERY * _1 }
      end
      found.select { _1 > thing.made_at && _1 >= from && _1 <= to && _1 < thing.stop_at }
    end

    # start + step, start + 2 step, ... from from to to.
    def self.every(start, step, from, to)
      first = [ ((from.to_r - start.to_r) / step.to_i).ceil, 1 ].max
      last = ((to.to_r - start.to_r) / step.to_i).floor
      (first..last).map { start + step * _1 }
    end

    # The first time from at on that a reminder about thing may go.
    def self.goes_at(thing, at)
      return at if allowed?(thing, at)

      last_hours = thing.lesson_at - LAST_HOURS if thing.lesson_at
      [ morning(at), (last_hours if last_hours && last_hours > at) ].compact.min
    end

    # 8 am at the end of the night at is in; nil by day.
    def self.morning(at)
      at = at.in_time_zone
      return if DAY_HOURS.cover?(at.hour)

      (at.hour >= DAY_HOURS.last ? at.tomorrow : at).change(hour: DAY_HOURS.first)
    end

    # A weather report's every 10 minutes and the last 3 hours ignore the night; the rest waits for 8 am.
    def self.allowed?(thing, at)
      thing.weather? || (thing.lesson_at && at >= thing.lesson_at - LAST_HOURS) || morning(at).nil?
    end
  end
end
