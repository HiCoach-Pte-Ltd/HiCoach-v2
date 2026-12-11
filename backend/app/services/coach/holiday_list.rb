module Coach
  # The coach's own holidays that haven't ended, soonest first, for "Your holidays" (spec, "Changing and
  # removing the coach's holidays", 9 Dec 2026). Every sentence is written here.
  class HolidayList
    def initialize(coach, now:)
      @coach = coach
      @today = now.in_time_zone.to_date
    end

    def call
      @holidays = CoachHoliday.where(coach_profile: @coach).where("ends_on >= ?", @today).order(:starts_on).to_a
      @holidays.map { entry(_1) }
    end

    private

    def entry(holiday)
      on_now = holiday.starts_on <= @today
      { id: holiday.id, starts_on: holiday.starts_on.iso8601, ends_on: holiday.ends_on.iso8601,
        dates: HolidayLines.range(holiday.starts_on, holiday.ends_on),
        days: (holiday.ends_on - holiday.starts_on).to_i + 1,
        on_now: on_now, when: on_now ? "On now" : starts_in(holiday.starts_on),
        back: "You're back #{Copy.day(back_on(holiday))}.",
        first_day_stays: holiday.starts_on < @today }
    end

    # The first day after this holiday that no other holiday of the coach's covers: a holiday that runs
    # straight into the next one isn't a day back (issue #256).
    def back_on(holiday)
      day = holiday.ends_on + 1
      @holidays.each { day = _1.ends_on + 1 if _1.starts_on <= day && _1.ends_on >= day }
      day
    end

    # "Starts tomorrow", "Starts in 12 days", "Starts in 3 weeks", "Starts in 2 months".
    def starts_in(starts_on)
      days = (starts_on - @today).to_i
      return "Starts tomorrow" if days == 1
      return "Starts in #{days} days" if days < 14
      return "Starts in #{days / 7} weeks" if days < 60

      "Starts in #{days / 30} months"
    end
  end
end
