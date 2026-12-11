module Requests
  # A time the student sets themself on the booking page (spec, "A custom time, 11 Dec 2026"): a day,
  # a start and an end, in 15-minute steps, 30 minutes to 2 hours long, asked for as one lesson.
  # Outside the coach's weekly hours is allowed (Decided, Joshua), but it must not clash with what
  # takes a start on the page: a lesson, a class, a weekly time, a holiday or Google Calendar busy
  # time, with the coach's travel time around lessons and classes. The minimum notice and the 4 weeks
  # still apply. A coach can turn custom times off (coach_profiles.custom_times); it starts on.
  class CustomTime
    STEP = 15
    # The lengths, in minutes: 30 minutes to 2 hours.
    MINUTES = (30..120).step(STEP).to_a.freeze
    DAY_MINUTES = 24 * 60

    attr_reader :starts_at, :minutes

    # From what the page sends: day "2026-12-16", starts "18:15" and minutes "75". nil when one of
    # them can't be read, the start isn't on a 15-minute step, the length isn't one of MINUTES, or the
    # lesson wouldn't end on the same day.
    def self.read(day: nil, starts: nil, minutes: nil)
      date = Date.iso8601(day.to_s) if day.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)
      clock = /\A(\d{2}):(\d{2})\z/.match(starts.to_s)
      length = MINUTES.find { _1.to_s == minutes.to_s }
      return unless date && clock && length

      minute = clock[1].to_i * 60 + clock[2].to_i
      return unless (minute % STEP).zero? && minute + length < DAY_MINUTES

      new(date.in_time_zone + minute.minutes, length)
    rescue Date::Error
      nil
    end

    def initialize(starts_at, minutes)
      @starts_at = starts_at
      @minutes = minutes
    end

    def ends_at = starts_at + minutes.minutes
    def date = starts_at.to_date

    # What the page sends for it, as read reads it.
    def params = { day: date.iso8601, starts: starts_at.strftime("%H:%M"), minutes: minutes.to_s }

    # Whether the coach can be asked for it now:
    #   :free      nothing of the coach's takes it
    #   :taken     something does, or is too close for the coach's travel time (never said which)
    #   :too_soon  it starts sooner than the coach's minimum notice, or has started
    #   :too_far   after the 4 weeks the page goes up to
    def check(coach_profile, now:)
      return :too_soon if starts_at < Book.earliest(coach_profile, now)
      return :too_far if date > Book.last_date(now)

      slots = Coach::FreeSlots.new(coach_profile, date: date, length_minutes: minutes, now: now, travel_minutes: coach_profile.travel_minutes)
      slots.nothing_on?(starts_at, ends_at) ? :free : :taken
    end

    # Whether a time isn't inside one block of the coach's weekly hours. hours: the coach's
    # WeeklyAvailability rows.
    def self.outside_hours?(hours, starts_at, ends_at)
      from = starts_at.in_time_zone
      start_minute = from.hour * 60 + from.min
      end_minute = start_minute + ((ends_at - starts_at) / 60).round
      hours.none? { _1.weekday == from.to_date.cwday && _1.start_minute <= start_minute && end_minute <= _1.end_minute }
    end
  end
end
