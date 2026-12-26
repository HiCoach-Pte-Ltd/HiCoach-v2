module Admin
  # Staff close one day for a coach who can't use the phone: in hospital, say. It is a holiday of one day (Holidays::Set),
  # as if the coach had set it: every lesson and class still to come that day is cancelled, nobody is charged, the students
  # are told that the coach is away, requests for that day are declined and nobody can book it. The coach finds it under
  # their holidays and can take it away. Only the penalty points are left out. What staff typed is kept with who pressed
  # (StaffAction), and nobody outside HiCoach reads it.
  class CoachDays
    DAYS = 7

    # One day: what is booked on it, as staff read it before they press.
    Day = Data.define(:date, :lessons, :classes) do
      # "Sat 19 Dec: 2 lessons and 1 class", "Sun 20 Dec: nothing booked"
      def line = "#{Copy.day(date)}: #{CoachDays.counts(lessons, classes) || 'nothing booked'}"
      # What the page's box sends: the day, and what it said is booked.
      def value = "#{date.iso8601} #{lessons} #{classes}"
    end

    # "2 lessons and 1 class", or nil for none.
    def self.counts(lessons, classes)
      [ [ lessons, "lesson" ], [ classes, "class" ] ].reject { _1.first.zero? }.map { |n, word| "#{n} #{word.pluralize(n)}" }.to_sentence.presence
    end

    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now
    end

    # Today and the days after it, DAYS of them, without those that are a holiday already.
    def days
      lessons, classes = [ Lesson.where(status: %w[confirmed waiting_for_student]), GroupClass.where(status: "open") ].map do |all|
        all.where(coach_profile: @coach, starts_at: @now..dates.last.end_of_day).pluck(:starts_at).map { _1.in_time_zone.to_date }.tally
      end
      holidays = CoachHoliday.where(coach_profile: @coach).where("starts_on <= ? AND ends_on >= ?", dates.last, dates.first).pluck(:starts_on, :ends_on)
      dates.reject { |date| holidays.any? { |from, to| (from..to).cover?(date) } }
           .map { Day.new(date: _1, lessons: lessons.fetch(_1, 0), classes: classes.fetch(_1, 0)) }
    end

    # date: Day#value. When more is booked by now than the page said, nothing is closed. The day alone isn't compared.
    # What was done, for staff: "Sat 19 Dec is closed: 2 lessons and 1 class cancelled. The students have been told."
    def close(date, reason:, by:)
      reason = reason.to_s.strip
      raise Refused.new("Write why this day is closed.", field: :reason) if reason.empty?
      raise Refused.new("Keep the reason under #{AccountSwitch::NOTE_MAX} characters.", field: :reason) if reason.length > AccountSwitch::NOTE_MAX

      date, *said = date.to_s.split
      date = dates.find { _1.iso8601 == date } or raise Refused.new("Pick one of the next #{DAYS} days.", field: :date)
      CoachLock.with(@coach) do
        raise Refused, "#{@coach.user.name}'s account is off, so there is nothing to close." if Identity::Access.refused?(@coach.user.reload)
        refuse_more_than!(date, said) if said.any?

        preview = Coach::HolidayPreview.new(@coach, starts_on: date, ends_on: date, now: @now)
        preview.call
        done = CoachDays.counts(preview.items.size + preview.unclaimed_links.size, preview.classes.size) || "nothing"
        # A link nobody has claimed has nobody to tell.
        told = preview.items.any? || preview.class_joined.values.sum.positive?
        Holidays::Set.new(@coach, starts_on: date, ends_on: date, now: @now, points: false).call
        StaffAction.create!(staff: by, coach_profile: @coach, words: "Closed #{Copy.day(date)}, #{done} cancelled (#{reason})")
        "#{Copy.day(date)} is closed: #{done} cancelled.#{' The students have been told.' if told}"
      end
    rescue ::Requests::Refused => e
      raise Refused, e.code == "holiday_overlaps" ? "#{@coach.user.name} has a holiday on that day already." : e.message
    end

    private

    # Less is no reason to wait (SwitchedOff::Booked#refuse_more_than!).
    def refuse_more_than!(date, said)
      day = days.find { _1.date == date }
      return unless day && [ day.lessons, day.classes ].zip(said).any? { |now, was| now > was.to_i }

      raise Refused, "Nothing is closed: more is booked than when you opened this page. #{day.line}. Check it below, then press again."
    end

    def dates = @dates ||= @now.in_time_zone.to_date.then { (_1...(_1 + DAYS)).to_a }
  end
end
