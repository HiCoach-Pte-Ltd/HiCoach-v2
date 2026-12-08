module Student
  # The sentences that say what a change to a weekly lesson changes, for the student's pages (the
  # coach's request, the student's own request, and the move page).
  module ChangeLines
    # "From Sat 12 Dec, every Sun at 9:00 am." for a change for good; for one until a date, "From
    # Sat 12 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am." and its first new time.
    def self.change(request)
      lesson = request.lesson
      from_on = lesson.series_usual_starts_at.in_time_zone.to_date
      return Coach::RescheduleLines.all_later(from_on, request.new_starts_at) if request.scope == "all_later"

      "#{period(lesson, request.until_on)} The first new time is #{Copy.day_time(request.new_starts_at)}."
    end

    # "From Sat 12 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am."
    def self.period(lesson, until_on)
      series = lesson.recurring_series
      back = Series::Occurrences.new(series).pattern_start((until_on + 7).in_time_zone + series.start_minute.minutes)
      Coach::RescheduleLines.period(lesson.series_usual_starts_at.in_time_zone.to_date, until_on, back)
    end

    # One line for each week the coach isn't free at the new time: left out, or given another time.
    def self.weeks(request)
      coach = Copy.first_name(request.lesson.coach_profile.user.name)
      request.reschedule_request_weeks.sort_by(&:usual_starts_at).map do |week|
        if week.choice == "move"
          "The lesson of the week of #{Copy.day(week.usual_starts_at)} is at #{Copy.day_time(week.new_starts_at)} instead."
        else
          "No lesson in the week of #{Copy.day(week.usual_starts_at)}: #{coach} isn't free at the new time."
        end
      end
    end
  end
end
