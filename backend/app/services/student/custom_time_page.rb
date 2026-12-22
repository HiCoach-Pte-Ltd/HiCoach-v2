module Student
  # The custom time on a coach's booking page, hicoach.app/daniel-reyes/custom (spec, "A custom time,
  # 11 Dec 2026"): the day, the start and the end, and at once whether the coach is free then
  # ("Daniel has nothing on then." or "Daniel isn't free 6:00 to 7:00 pm.", never why or who), with
  # what the lesson costs. "Next" takes the time back to the booking page for the rest of the form.
  # Whether the coach is free is Requests::CustomTime#check; every sentence is written here.
  class CustomTimePage
    # value: what the form sends; label: what the list shows; current: the one picked.
    Choice = Data.define(:value, :label, :current)
    # Where the start opens when none is picked: 9:00 am, or the first 15 minutes after the minimum notice.
    OPENS_AT = 9 * 60

    attr_reader :time

    # day, starts and minutes: as the page sends them (Requests::CustomTime.read). A start late in
    # the day keeps the longest end that day; when they can't be read at all it opens on day (or the
    # first day that can be asked for) for minutes (1 h when that isn't a length here).
    def initialize(coach_profile, user, now:, day: nil, starts: nil, minutes: nil)
      @coach = coach_profile
      @user = user
      @now = now
      @picked = Requests::CustomTime.read(day: day, starts: starts, minutes: minutes)
      @time = @picked || longest_that_day(day, starts) || opening(day, minutes)
    end

    # Whether the page is there for this person: signed in, able to book now, and the coach takes
    # custom times. Otherwise it goes back to the booking page.
    def open? = @coach.custom_times && BookingPage.new(@coach, @user, now: @now).state == :open

    # Whether a time was sent and could be read (not the one the page opens on).
    def picked? = !@picked.nil?

    def free? = answer == :free

    def coach_first_name = Copy.first_name(@coach.user.name)
    def title = "Custom time"
    def path = "/#{@coach.slug}/custom"
    def check_path = "#{path}/check"
    def booking_path = "/#{@coach.slug}"
    def back_path = "#{booking_path}#book"
    def back_label = "Back to the times"
    def next_label = "Next"
    def check_label = "Check this time"
    def day_label = "Day"
    def starts_label = "Starts"
    def ends_label = "Ends"
    # This page with the time, where the booking page sends a time that can't be asked for.
    def time_path = "#{path}?#{@time.params.to_query}"
    # The booking page with the time in place of the starts, which "Next" opens.
    def form_path = "#{booking_path}?#{@time.params.to_query}"

    # "Tennis with Daniel, S$80 an hour"; "With Daniel" when the coach teaches several sports.
    def with_line
      sports = Requests::Book.coach_sports(@coach)
      return "With #{coach_first_name}" unless sports.one?

      "#{sports.first.sport.name} with #{coach_first_name}, #{Copy.money(sports.first.hourly_rate_cents)} an hour"
    end

    # Whether the coach is free then, in one sentence; never why not, or who has the time.
    def said_line
      case answer
      when :free then "#{coach_first_name} has nothing on then."
      when :taken then "#{coach_first_name} isn't free #{Copy.times(@time.starts_at, @time.ends_at)}."
      when :too_far then "#{coach_first_name} takes bookings up to #{Copy.day(Requests::Book.last_date(@now))}. Pick an earlier day."
      else too_soon_line
      end
    end

    # "Wed 16 Dec, 6:00 to 7:15 am"
    def span = "#{Copy.day(@time.starts_at)}, #{Copy.times(@time.starts_at, @time.ends_at)}"

    # What the lesson costs, the hourly rate for its minutes: "1 h 15 min, S$100"; with several
    # sports, "Tennis: 1 h 15 min, S$100" for each.
    def price_lines
      sports = Requests::Book.coach_sports(@coach)
      sports.map do |coach_sport|
        line = "#{Copy.duration(@time.minutes)}, #{Copy.money(Requests::Book.price_cents(coach_sport, @time.minutes))}"
        sports.one? ? line : "#{coach_sport.sport.name}: #{line}"
      end
    end

    # The days of the 4 weeks the page goes up to.
    def days
      (today..Requests::Book.last_date(@now)).map { Choice.new(value: _1.iso8601, label: Copy.day(_1), current: _1 == @time.date) }
    end

    # Every 15 minutes of the day that leaves room for the shortest lesson.
    def starts
      midnight = @time.date.in_time_zone
      (0...(Requests::CustomTime::DAY_MINUTES - Requests::CustomTime::MINUTES.first)).step(Requests::CustomTime::STEP).map do |minute|
        at = midnight + minute.minutes
        Choice.new(value: at.strftime("%H:%M"), label: Copy.time(at), current: at == @time.starts_at)
      end
    end

    # The ends 30 minutes to 2 hours after the start, on the same day. The value is the length.
    def ends
      Requests::CustomTime::MINUTES.filter_map do |minutes|
        ends_at = @time.starts_at + minutes.minutes
        next unless ends_at.to_date == @time.date

        Choice.new(value: minutes.to_s, label: Copy.time(ends_at), current: minutes == @time.minutes)
      end
    end

    # Requests::CustomTime#check: :free, :taken, :too_soon or :too_far.
    def answer = @answer ||= @time.check(@coach, now: @now)

    private

    def today = @now.in_time_zone.to_date

    def too_soon_line
      hours = @coach.minimum_notice_hours
      return "That time has passed. Pick a later one." if hours.zero?

      "#{coach_first_name} needs #{hours == 1 ? "an hour's" : "#{hours} hours'"} notice. Pick a later time."
    end

    def longest_that_day(day, starts)
      Requests::CustomTime::MINUTES.reverse_each.lazy.filter_map { Requests::CustomTime.read(day: day, starts: starts, minutes: _1) }.first
    end

    # The time the page opens on: 9:00 am on the day asked for, or the first day of the 4 weeks, but
    # not sooner than the minimum notice allows; the next day at 9:00 am when that leaves no room.
    def opening(day, minutes)
      length = Requests::CustomTime::MINUTES.find { _1.to_s == minutes.to_s } || Requests::Book::DEFAULT_LENGTH
      step = Requests::CustomTime::STEP * 60
      earliest = Time.zone.at((Requests::Book.earliest(@coach, @now).to_i / step.to_f).ceil * step)
      date = (today..Requests::Book.last_date(@now)).find { _1.iso8601 == day.to_s } || earliest.to_date
      at = [ date.in_time_zone + OPENS_AT.minutes, earliest ].max
      Requests::CustomTime.read(day: at.to_date.iso8601, starts: at.strftime("%H:%M"), minutes: length) ||
        Requests::CustomTime.new((at.to_date + 1).in_time_zone + OPENS_AT.minutes, length)
    end
  end
end
