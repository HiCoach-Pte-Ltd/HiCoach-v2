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
        "#{Coach::RescheduleLines.back(Coach::RescheduleLines.week_start(request.lesson, request.until_on + 7))}"
    end

    # Before a new time is picked: "From Sat 12 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am."
    def self.period(lesson, until_on)
      Coach::RescheduleLines.period(lesson, until_on)
    end

    def self.usual_on(lesson) = lesson.series_usual_starts_at.in_time_zone.to_date

    private_class_method :usual_on

    # One line for each week the coach isn't free at the new time: left out, or given another time.
    def self.weeks(request)
      coach = Copy.first_name(request.lesson.coach_profile.user.name)
      request.reschedule_request_weeks.sort_by(&:usual_starts_at).map do |week|
        day = Copy.day(Coach::RescheduleLines.changed_week(request, week))
        if week.choice == "move"
          "The lesson of the week of #{day} is at #{Copy.day_time(week.new_starts_at)} instead."
        else
          "No lesson in the week of #{day}: #{coach} isn't free at the new time."
        end
      end
    end
  end
end
