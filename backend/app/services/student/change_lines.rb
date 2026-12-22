module Student
  # The sentences that say what a change to a weekly lesson changes, for the student's pages (the
  # coach's request, the student's own request, and the move page).
  module ChangeLines
    # "From Sun 13 Dec, every Sun at 9:00 am." for a change for good; for one until a date, "From Sun 13 Dec
    # until Sun 3 Jan, every Sun at 9:00 am. After that, back to Saturdays at 11:00 am." The dates are the new
    # lessons' own: the new day can be earlier in the week than the usual one.
    def self.change(request)
      starts_at = request.new_starts_at
      return Coach::RescheduleLines.all_later(starts_at) if request.scope == "all_later"

      last_on = starts_at.in_time_zone.to_date + (request.until_on - usual_on(request.lesson))
      "From #{Copy.day(starts_at)} until #{Copy.day(last_on)}, #{Coach::RescheduleLines.every(starts_at)}. " \
        "#{Coach::RescheduleLines.back(back_at(request.lesson, request.until_on))}"
    end

    # Before a new time is picked: "From Sat 12 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am."
    def self.period(lesson, until_on)
      Coach::RescheduleLines.period(usual_on(lesson), until_on, back_at(lesson, until_on))
    end

    def self.usual_on(lesson) = lesson.series_usual_starts_at.in_time_zone.to_date

    # The first week after the change, in the weekly pattern.
    def self.back_at(lesson, until_on)
      series = lesson.recurring_series
      Series::Occurrences.new(series).pattern_start((until_on + 7).in_time_zone + series.start_minute.minutes)
    end
    private_class_method :usual_on, :back_at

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
