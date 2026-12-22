module Coach
  # "Students away", the holiday outlook (docs/requirements.md, "Holiday outlook"): a month of days and
  # weeks with the lessons students' holidays take out, and what each would have paid the coach after
  # HiCoach's fee. A day counts only the students who miss a lesson that day (Joshua, 11 Dec 2026).
  # A group class place given up for a holiday isn't counted in the money or the lessons; the notes say how many
  # there are. The app works nothing out.
  class StudentsAway
    MONTH = InsightsPeriod::MONTH
    MONTHS_AHEAD = 12

    Missed = Data.define(:learner, :date, :cents)
    # A lesson, a week to come or a class that is still on.
    Planned = Data.define(:date, :cents)

    # period: "2026-12"; anything but this month and the 12 after it is this month.
    def initialize(coach_profile, period: nil, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
      @today = @now.to_date
      @month = period.to_s.match?(MONTH) ? Date.strptime(period, "%Y-%m") : this_month
      @month = this_month unless offered?(@month)
      @from = @month.beginning_of_week
      @to = @month.end_of_month.end_of_week
    end

    def call
      { period: key(@month), title: title(@month), earlier: link(@month << 1), later: link(@month >> 1),
        choices: (0..MONTHS_AHEAD).map { link(this_month >> _1) },
        summary: summary, quietest: quietest && { starts_on: quietest.iso8601, label: "Quietest week", line: dates(quietest, quietest + 6) },
        selected: (quietest || (mondays.find { _1 + 6 >= @today } || mondays.first)).iso8601,
        weeks: mondays.map { week(_1) } }
    end

    private

    def this_month = @today.beginning_of_month
    def offered?(month) = (this_month..(this_month >> MONTHS_AHEAD)).cover?(month)
    def key(month) = month.strftime("%Y-%m")
    def title(month) = month.strftime("%B %Y")
    def link(month) = ({ key: key(month), label: title(month) } if offered?(month))
    def mondays = (@from..@to).step(7).to_a

    # "21 to 27 Dec", "28 Dec to 3 Jan"; one day: "28 Dec".
    def dates(from, to)
      last = to.strftime("%-d %b")
      return last if from == to

      "#{from.strftime(from.beginning_of_month == to.beginning_of_month ? '%-d' : '%-d %b')} to #{last}"
    end

    def summary
      list = missed_in(@month, @month.end_of_month)
      { label: "Lost to holidays in #{@month.strftime('%B')}", tone: list.empty? ? "none" : "lost",
        line: list.empty? ? "Nothing lost" : minus(cents(list)),
        note: [ list.empty? ? "No student is missing a lesson." : "#{count(list.size, 'lesson')}, #{count(learners(list), 'student')}",
                classes_note(@month, @month.end_of_month) ].compact.join(list.empty? ? " " : ". ") }
    end

    # The Monday of the week that loses the most, of those that aren't over; nil when none loses any.
    def quietest
      @quietest ||= mondays.reject { _1 + 6 < @today || holiday?(_1, _1 + 6) }
                           .map { [ _1, cents(missed_in(_1, _1 + 6)) ] }.select { |_, lost| lost.positive? }.max_by { |monday, lost| [ lost, -monday.jd ] }&.first
    end

    # {starts_on, tone, line, days, detail}. line: "-S$305", "None", or "Away" when the coach is.
    def week(monday)
      list = missed_in(monday, monday + 6)
      tone = tone(list, monday, monday + 6)
      { starts_on: monday.iso8601, tone: tone, line: { "lost" => minus((cents(list) / 100.0).round * 100), "none" => "None", "holiday" => "Away" }.fetch(tone),
        days: (monday..monday + 6).map { day(_1) }, detail: detail(list, monday, monday + 6) }
    end

    # students: how many miss a lesson that day. level: 0, or 1 for one lesson lost and 2 for more.
    def day(date)
      list = missed_in(date, date)
      { date: date.iso8601, day: date.day, this_month: date.beginning_of_month == @month, past: date < @today, today: date == @today,
        tone: tone(list, date, date), level: [ list.size, 2 ].min, students: learners(list), detail: detail(list, date, date) }
    end

    # What tapping a day or week shows.
    def detail(list, from, to)
      day = from == to
      { title: day ? from.strftime("%A %-d %B") : dates(from, to),
        line: list.empty? ? "Nothing lost" : "#{Copy.money(cents(list))} less than usual",
        note: [ classes_note(from, to), holiday_note(from, to) ].compact.join(" ").presence, students: students(list),
        still_on: (still_on(from, to) unless day), take_off: take_off(from, to) }
    end

    # The students who miss a lesson, the most money first.
    def students(list)
      list.group_by(&:learner).sort_by { |learner, lost| [ -cents(lost), learner.name ] }.map do |learner, lost|
        { learner_id: learner.id, name: learner.name, dates: away_dates(learner, lost.first.date), line: minus(cents(lost)), lessons: count(lost.size, "lesson") }
      end
    end

    # The dates of the holiday, nil once it has been removed and the lesson stayed cancelled.
    def away_dates(learner, date)
      holiday = student_holidays.find { _1.learner_id == learner.id && (_1.starts_on.._1.ends_on).cover?(date) }
      dates(holiday.starts_on, holiday.ends_on) if holiday
    end

    # What the coach would give up by going away too, {line, lessons}; nil for a week with nothing to
    # come. Lessons paid from credit the coach already has the money for count as lessons, not money.
    def still_on(from, to)
      list = planned.select { (from..to).cover?(_1.date) }
      return if list.empty?

      lessons = count(list.size, "lesson")
      cents(list).zero? ? { line: lessons, lessons: nil } : { line: Copy.money(cents(list)), lessons: lessons }
    end

    # The dates "Take time off" opens the holiday screen with; nil when they are over or share a
    # day with a holiday the coach already has.
    def take_off(from, to)
      first = [ from, @today ].max
      return if first > to || coach_holidays.any? { _1.starts_on <= to && _1.ends_on >= first }

      { label: "Take time off", from: first.iso8601, to: to.iso8601 }
    end

    def holiday_note(from, to)
      days = (from..to).count { holiday?(_1, _1) }
      return if days.zero?

      from == to || days == 7 ? "You're on holiday." : "You're on holiday for #{count(days, 'of these days', 'of these days')}."
    end

    # Places in group classes: what one earns depends on who else comes, so it has no amount here.
    def classes_note(from, to)
      places = given_up.count { (from..to).cover?(_1) }
      "#{count(places, 'group class place')} given up for a holiday, not counted here." if places.positive?
    end

    def tone(list, from, to)
      return "lost" if list.any?

      holiday?(from, to) ? "holiday" : "none"
    end

    # Whether the coach is on holiday on every one of the days.
    def holiday?(from, to) = (from..to).all? { |date| coach_holidays.any? { (_1.starts_on.._1.ends_on).cover?(date) } }

    def missed_in(from, to) = missed.select { (from..to).cover?(_1.date) }
    def cents(list) = list.sum(&:cents)
    def learners(list) = list.map { _1.learner.id }.uniq.size
    def minus(cents) = Copy.signed_money(-cents)
    def count(number, one, many = "#{one}s") = "#{number} #{number == 1 ? one : many}"

    # The lessons and weeks already cancelled for a student's holiday, and the weeks in one that aren't
    # kept anywhere yet.
    def missed
      @missed ||= LostLessons.new(@coach, range: range).call.select { _1.reason == "holiday" }.map { Missed.new(learner: _1.learner, date: _1.starts_at.to_date, cents: _1.cents) } +
                  ahead.away.reject(&:recorded).map { Missed.new(learner: _1.learner, date: _1.starts_at.to_date, cents: _1.cents) }
    end

    # The date of each place in a class that is on, given up since a holiday over it was set.
    def given_up
      @given_up ||= begin
        places = GroupClassPlace.where(status: "cancelled", cancelled_reason: nil).where.not(cancelled_at: nil).joins(:group_class).includes(:group_class)
                                .where(group_classes: { coach_profile_id: @coach.id, status: "open", starts_at: range }).to_a
        there = GroupClassPlace.confirmed.where(group_class_id: places.map(&:group_class_id)).pluck(:group_class_id, :learner_id).to_set
        holidays = StudentHoliday.where(learner_id: places.map(&:learner_id), coach_profile_id: [ nil, @coach.id ]).group_by(&:learner_id)
        gone = places.select do |place|
          !there.include?([ place.group_class_id, place.learner_id ]) && holidays[place.learner_id]&.any? do |holiday|
            (holiday.starts_on..holiday.ends_on).cover?(place.group_class.starts_at.to_date) && place.cancelled_at >= holiday.created_at
          end
        end
        gone.uniq { [ _1.group_class_id, _1.learner_id ] }.map { _1.group_class.starts_at.to_date }
      end
    end

    def planned
      @planned ||= begin
        expected = ExpectedEarnings.new(@coach, now: @now)
        booked = expected.lessons(range) + expected.classes(range)
        booked.map { |one, cents| Planned.new(date: one.starts_at.in_time_zone.to_date, cents: cents) } +
          ahead.to_come.map { Planned.new(date: _1.starts_at.to_date, cents: _1.cents) }
      end
    end

    def range = @from.in_time_zone...(@to + 1).in_time_zone

    # Weeks already started are left alone.
    def ahead = @ahead ||= WeeksAhead.new(@coach, range: [ range.begin, @now ].max...range.end)
    def coach_holidays = @coach_holidays ||= CoachHoliday.where(coach_profile: @coach).where("ends_on >= ? AND starts_on <= ?", @from, @to).to_a

    def student_holidays
      @student_holidays ||= StudentHoliday.where(learner_id: missed.map { _1.learner.id }.uniq, coach_profile_id: [ nil, @coach.id ]).to_a
    end
  end
end
