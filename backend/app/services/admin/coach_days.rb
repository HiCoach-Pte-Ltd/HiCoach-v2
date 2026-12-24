module Admin
  # Staff cancel everything a coach still has on one day, for a coach who can't use the phone: in hospital, say. Each
  # lesson and class is cancelled as when the coach cancels it for "I'm not able to make it" (Lessons::CancelByCoach,
  # GroupClasses::Cancel): the students are told and nobody is charged. Only the penalty points are left out. Weekly
  # lessons and classes carry on in their other weeks. A booking the coach hasn't answered isn't touched: it lapses by
  # itself. What staff typed is kept with who pressed (StaffAction) and nobody outside HiCoach reads it.
  # shortcut: the lesson's own page still names the coach as who cancelled it, add a "by" when staff need it there.
  class CoachDays
    DAYS = 7

    # One day with something to cancel.
    Day = Data.define(:date, :lessons, :classes) do
      # "2 lessons and 1 class"
      def line
        [ [ lessons.size, "lesson" ], [ classes.size, "class" ] ].reject { _1.first.zero? }.map { |n, word| "#{n} #{word.pluralize(n)}" }.to_sentence
      end
    end

    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now
    end

    # The days from today on, DAYS of them, that have something to cancel.
    def days
      today = @now.in_time_zone.to_date
      (today...(today + DAYS)).map { day(_1) }.reject { _1.lessons.empty? && _1.classes.empty? }
    end

    # The day as it was cancelled.
    def cancel(date, reason:, by:)
      reason = reason.to_s.strip
      raise Refused.new("Write why these lessons are cancelled.", field: :reason) if reason.empty?
      raise Refused.new("Keep the reason under #{AccountSwitch::NOTE_MAX} characters.", field: :reason) if reason.length > AccountSwitch::NOTE_MAX

      CoachLock.with(@coach) do
        day = days.find { _1.date.iso8601 == date.to_s }
        raise Refused, "Nothing is left to cancel on that day." unless day

        day.lessons.each { Lessons::CancelByCoach.new(@coach, _1, reason: "other", scope: "this_lesson", now: @now, points: false).call }
        day.classes.each { GroupClasses::Cancel.new(@coach, _1, reason: "other", scope: "this_class", now: @now, points: false).call }
        StaffAction.create!(staff: by, coach_profile: @coach, words: "Cancelled #{day.line} on #{Copy.day(day.date)} (#{reason})")
        day
      end
    rescue ::Requests::Refused => e
      raise Refused, e.message
    end

    private

    def day(date)
      hours = [ @now, date.beginning_of_day ].max..date.end_of_day
      Day.new(date: date,
              lessons: Lesson.where(coach_profile: @coach, status: Lessons::CancelByCoach::CANCELLABLE_STATUSES, starts_at: hours)
                             .where("starts_at > ?", @now).order(:starts_at).to_a,
              classes: @coach.group_classes.where(status: "open", starts_at: hours).where("starts_at > ?", @now).order(:starts_at).to_a)
    end
  end
end
