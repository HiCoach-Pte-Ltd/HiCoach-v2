module Coach
  # "Stats" in the Wallet tab (docs/requirements.md, "Earnings dashboard"), over the period the coach
  # picks (InsightsPeriod): how the open hours were used, the busy and empty hours, how lessons went,
  # who opens the booking page, new and returning students, what weather took, and the students to get in touch with now. The app works nothing out.
  class StatsPage
    AVERAGE_MONTHS = 12

    def initialize(coach_profile, period: nil, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
      @taught = TaughtTime.new(coach_profile, now: @now)
      @period = InsightsPeriod.for(coach_profile, period, taught: @taught, now: @now)
      @open_hours = OpenHours.new(coach_profile, taught: @taught, now: @now)
    end

    def call
      @period.header.merge(
        hours: hours, rest: rest,
        busy_hours: BusyHours.new(@open_hours, period: @period, now: @now).call,
        lessons: lessons,
        booking_page: PageVisits.new(@coach, period: @period, now: @now).call,
        students: StudentMix.new(@coach, period: @period, now: @now).call,
        weather: WeatherHours.new(@coach, period: @period).call,
        contacts: StudentsToContact.new(@coach, now: @now).call
      )
    end

    private

    def this_month? = @period.month? && @period.now?

    # {title, line: "64% taken", parts, note: "Your average month is 58%", opens}; line is nil and note says
    # why when no hour was open. opens: "weekly_hours" when note sends the coach there, else nil.
    def hours
      split = @open_hours.past(@period.from, @period.to)
      title = this_month? ? "Your open hours, #{@now.strftime('%B')} so far" : "Your open hours #{@period.words}"
      return { title: title, line: nil, parts: [], note: no_hours_note, opens: ("weekly_hours" if no_weekly_hours?) } unless split.open.positive?

      { title: title, line: "#{split.lessons_percent}% taken", parts: parts(split, free: "Free"), note: average_note, opens: nil }
    end

    # {title: "Rest of December", parts}, or nil when the month is over or has no open hour left.
    def rest
      return unless this_month?

      split = @open_hours.ahead(@period.to)
      { title: "Rest of #{@now.strftime('%B')}", parts: parts(split, free: "Still free") } if split.open.positive?
    end

    # [{key, label, line: "18 h", percent}]. The percentages add up to 100.
    def parts(split, free:)
      lessons = split.lessons_percent
      travel = [ split.travel_percent, 100 - lessons ].min
      [ [ "lessons", "Lessons", split.lessons, lessons ], [ "travel", "Travel", split.travel, travel ],
        [ "free", free, split.free, 100 - lessons - travel ] ].map do |key, label, seconds, percent|
        { key: key, label: label, line: "#{TaughtTime.hours(seconds / 60)} h", percent: percent }
      end
    end

    def no_hours_note
      return "Set your weekly hours in Settings to see how full they are." if no_weekly_hours?

      @taught.first_on ? "No open hours in this time." : "This fills in after your first lesson."
    end

    def no_weekly_hours? = @coach.weekly_availabilities.empty?

    # Over the last 12 months that are over, whatever period is shown.
    def average_note
      months = @period.full_months.last(AVERAGE_MONTHS).map { |month| @open_hours.past(month, month.end_of_month) }.select { _1.open.positive? }
      "Your average month is #{(months.sum { _1.lessons * 100.0 / _1.open } / months.size).round}%" if months.any?
    end

    # {rows: [{label, line}], note}: how quickly requests were answered (Admin::ResponseTimes), and the
    # lessons of the period that were cancelled, that weather stopped, or that the student missed. The last
    # shows only when the coach recorded one: a 0 would say that nobody missed a lesson. note tells a
    # coach with a group class in the period where classes count on the whole screen: in hours, rest and busy_hours,
    # not here (LostLessons), or in booking_page, students or weather.
    def lessons
      answers = Admin::ResponseTimes.bookings_of(@coach, range: @period.range, now: @now)
      counts = LostLessons.new(@coach, range: @period.range).counts
      missed = StudentNoShows.recorded.where(coach_profile: @coach, starts_at: @period.range).count
      rows = [ ([ "You usually answer requests in", Admin::ResponseClock.words(answers.typical) ] if answers.typical),
               ([ "Requests not answered in time", answers.missed.to_s ] if answers.missed.positive?),
               [ "Cancelled by students", counts["student"].to_s ], [ "You cancelled or were away", counts["coach"].to_s ],
               [ "Cancelled or stopped by weather", counts["weather"].to_s ],
               ([ "Student didn't show up", missed.to_s ] if missed.positive?) ]
      notes = [ ("Group classes count in your open hours and in busy and empty hours, but not in the other numbers on this page." if GroupClass.exists?(coach_profile: @coach, starts_at: @period.range)),
                ("10 pm to 10 am doesn't count in your answer time, unless you answer at night." if answers.typical) ]
      { rows: rows.compact.map { |label, line| { label: label, line: line } }, note: notes.compact.join(" ").presence }
    end
  end
end
