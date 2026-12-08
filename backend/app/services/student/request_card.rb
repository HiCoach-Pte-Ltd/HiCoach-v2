module Student
  # On a lesson's page: the coach's request to move the lesson, for the person who pays to accept
  # or decline (spec, "Rescheduling" and "Student side, 8 Dec 2026"). One new time; several, of
  # which the student picks one (a time that can't be had any more shows "No longer free"); or a
  # change to a weekly lesson, until a date or for good, with the weeks it leaves out. Every
  # sentence is written here; the view shows it as given.
  class RequestCard
    # One offered time: its button's words, what the form sends, and whether it can still be picked.
    Choice = Data.define(:label, :starts_at, :free)

    NO_LONGER_FREE = Coach::Requests::NO_LONGER_FREE

    attr_reader :request

    # The coach's request waiting on the lesson for this login to answer, or nil.
    def self.for(lesson, user, now:)
      return unless lesson.status == "confirmed" && lesson.starts_at > now && lesson.payer_id == user.id

      request = lesson.reschedule_requests.where(status: "waiting").where.not(requested_by_id: user.id)
                      .includes(:reschedule_request_times, :reschedule_request_weeks).first
      new(request, now: now) if request
    end

    def initialize(request, now:)
      @request = request
      @lesson = request.lesson
      @now = now
    end

    def coach_first_name = Copy.first_name(@lesson.coach_profile.user.name)
    def accept_path = "/home/lessons/#{@lesson.id}/requests/#{@request.id}/accept"
    def decline_path = "/home/lessons/#{@lesson.id}/requests/#{@request.id}/decline"

    def title
      series_change? ? "#{coach_first_name} asks to change the weekly lesson" : "#{coach_first_name} asks to move this lesson"
    end

    # The sentences under the title.
    def lines
      [ change_line, *week_lines, stays_line, "Moving a lesson is free." ].compact
    end

    # The times to pick from, earliest first.
    def choices
      @choices ||= @request.times.map do |time|
        Choice.new(label: Copy.day_time(time.starts_at), starts_at: time.starts_at.in_time_zone.iso8601,
                   free: Reschedules::Answer.free?(@request, time, @lesson, now: @now))
      end
    end

    def several? = @request.several_times?

    # "Accept" for one time; for several each button names its time.
    def accept_label(choice) = several? ? "Accept #{choice.label}" : "Accept"

    def decline_label = "Decline"

    # What the lesson's page says once it is answered.
    def self.accepted_notice(request, lesson)
      coach = Copy.first_name(lesson.coach_profile.user.name)
      if request.scope == "this_lesson"
        "The lesson is now #{Copy.day_time(lesson.starts_at)}. #{coach} has been told."
      else
        "The weekly lesson is changed, starting #{Copy.day_time(lesson.starts_at)}. #{coach} has been told."
      end
    end

    def self.declined_notice(lesson)
      "The lesson stays at #{Copy.day_time(lesson.starts_at)}. #{Copy.first_name(lesson.coach_profile.user.name)} has been told."
    end

    private

    def series_change? = @request.scope != "this_lesson"

    def change_line
      return "Pick the time that suits you, or decline." if several?
      return "New time: #{Copy.day_time(@request.new_starts_at)}." unless series_change?

      from_on = @lesson.series_usual_starts_at.in_time_zone.to_date
      if @request.scope == "all_later"
        Coach::RescheduleLines.all_later(from_on, @request.new_starts_at)
      else
        series = @lesson.recurring_series
        back = Series::Occurrences.new(series).pattern_start((@request.until_on + 7).in_time_zone + series.start_minute.minutes)
        "#{Coach::RescheduleLines.period(from_on, @request.until_on, back)} The first new time is #{Copy.day_time(@request.new_starts_at)}."
      end
    end

    # The weeks the coach isn't free at the new time: left out, or given another time.
    def week_lines
      @request.reschedule_request_weeks.sort_by(&:usual_starts_at).map do |week|
        if week.choice == "move"
          "The lesson of the week of #{Copy.day(week.usual_starts_at)} is at #{Copy.day_time(week.new_starts_at)} instead."
        else
          "No lesson in the week of #{Copy.day(week.usual_starts_at)}: #{coach_first_name} isn't free at the new time."
        end
      end
    end

    def stays_line
      "If you don't answer by #{Copy.day_time(@request.answer_by)}, the lesson stays at #{Copy.day_time(@lesson.starts_at)}."
    end
  end
end
