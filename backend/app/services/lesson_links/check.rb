module LessonLinks
  # What New lesson shows about a time before the link is sent (spec, "Lesson links and Invite: answers
  # of 7 Dec 2026"). A confirmed lesson, a week an active series holds, or a holiday stops the link
  # (the refusals of Requests::TimeCheck). A time outside the coach's weekly hours, or busy in their
  # Google Calendar, only warns: the coach is choosing. Other links and requests waiting for the time
  # don't count: whoever confirms first gets it. For a series, its first 4 weeks are checked: the
  # first must be free, a later week another series holds stops it, and a later week that is taken or
  # on holiday is skipped (said in the warnings). A weekly class at any of its weeks stops it too
  # (held_by_class), and stops a second weekly class the same way.
  class Check
    WEEKS_CHECKED = Series::Extend::AHEAD_DAYS / 7

    def self.for_params(coach_profile, params, now:)
      new(Form.new(coach_profile, params, now: now, time_only: true)).call
    end

    # until_date: a weekly class's end date, when it has one: weeks after it aren't checked.
    def initialize(form, until_date: nil)
      @form = form
      @coach = form.coach
      @until_date = until_date
    end

    # { refusal: nil or { code:, message: }, warnings: [String], price:, price_line:, hourly_rate_cents:,
    #   usual_hourly_rate_cents: } (the rate the price is at, and the coach's rate for the sport)
    def call
      warnings = []
      refusal = refusal_or_skipped_weeks(warnings)
      warnings.unshift(Copy.refusal("calendar_busy")) if calendar_busy?
      warnings.unshift(Copy.refusal("outside_hours")) if outside_hours?
      { refusal: refusal, warnings: warnings, price: Copy.money(@form.price_cents), price_line: "No travel fee for this place.",
        hourly_rate_cents: @form.rate_cents, usual_hourly_rate_cents: @form.usual_rate_cents }
    end

    # The weeks a series link makes lessons for now: the first 4 whose time is free (Create).
    def free_weeks
      weeks.select { free?(_1) }
    end

    def weeks
      count = @form.repeats ? WEEKS_CHECKED : 1
      all = Array.new(count) { |i| @form.starts_at + (7 * i).days }
      @until_date ? all.select { _1.in_time_zone.to_date <= @until_date } : all
    end

    private

    def refusal_or_skipped_weeks(warnings)
      class_series = weekly_class if @form.repeats
      return { code: "held_by_class", message: Copy.held_by_class(class_series) } if class_series

      weeks.each_with_index do |starts_at, i|
        Requests::TimeCheck.refuse_unless_free!(@coach, starts_at, starts_at + @form.duration_minutes.minutes)
      rescue Requests::Refused => e
        return { code: e.code, message: e.message } if i.zero? || e.code == "held_by_series"

        warnings << "#{Copy.day(starts_at)} is taken, so that week is skipped."
      end
      nil
    end

    # The coach's weekly class that has a class at one of this weekly lesson's or class's weeks, or
    # nil: nothing weekly can be set where a weekly class is (spec, "Weekly classes", 8 Dec 2026).
    # Checked far enough to meet a class that hasn't started yet, or to the end date.
    def weekly_class
      checker = GroupClasses::WeeklyHolds.checker(@coach)
      return unless checker.any?

      first_on = @form.starts_at.in_time_zone.to_date
      last_on = [ checker.check_until(first_on), @until_date ].compact.min
      starts = (first_on..last_on).step(7).map { @form.starts_at + (_1 - first_on).to_i.days }
      checker.class_at_any(starts, @form.duration_minutes.minutes)
    end

    def free?(starts_at)
      Requests::TimeCheck.refuse_unless_free!(@coach, starts_at, starts_at + @form.duration_minutes.minutes)
      true
    rescue Requests::Refused
      false
    end

    # Inside one block of the coach's hours on that weekday (Singapore time).
    def outside_hours?
      local = @form.starts_at.in_time_zone
      first = local.hour * 60 + local.min
      last = first + @form.duration_minutes
      @coach.weekly_availabilities.where(weekday: local.to_date.cwday).none? { _1.start_minute <= first && last <= _1.end_minute }
    end

    def calendar_busy?
      ends_at = @form.ends_at
      CalendarBusyBlock.where(user_id: @coach.user_id).where("starts_at < ? AND ends_at > ?", ends_at, @form.starts_at)
                       .any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, @form.starts_at, ends_at) }
    end
  end
end
