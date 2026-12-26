module Student
  # On a lesson's page: the coach's request to move the lesson, for the person who pays, or another
  # parent of the child (Family), to accept or decline (spec, "Rescheduling" and "Student side, 8 Dec 2026"). One new time; several, of
  # which the student picks one (a time that can't be had any more shows "No longer free"); or a
  # change to a weekly lesson, until a date or for good, with the weeks it leaves out. Every
  # sentence is written here; the view shows it as given.
  class RequestCard
    # One offered time: its button's words, what the form sends, and whether it can still be picked. shown goes with
    # the form (Reschedules::Answer.shown).
    Choice = Data.define(:label, :starts_at, :free, :shown)

    NO_LONGER_FREE = Coach::Requests::NO_LONGER_FREE

    attr_reader :request

    # The coach's request waiting on the lesson for this login to answer, or nil.
    def self.for(lesson, user, now:)
      return unless lesson.status == "confirmed" && lesson.starts_at > now && Family.member?(user, lesson)

      request = lesson.reschedule_requests.where(status: "waiting", requested_by_id: lesson.coach_profile.user_id)
                      .includes(:reschedule_request_times, :reschedule_request_weeks).first
      new(request, user, now: now) if request
    end

    # user: who reads it, the one who pays or another parent.
    def initialize(request, user, now:)
      @request = request
      @user = user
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
      [ change_line, *week_lines, stays_line, "Moving a lesson is free.", late_line, card_first_line ].compact
    end

    # The times to pick from, earliest first.
    def choices
      @choices ||= @request.times.map do |time|
        Choice.new(label: Copy.day_time(time.starts_at), starts_at: time.starts_at.in_time_zone.iso8601,
                   free: Reschedules::Answer.free?(@request, time, @lesson, now: @now),
                   shown: Reschedules::Answer.shown(@request, time.starts_at, @user, now: @now))
      end
    end

    def several? = @request.several_times?

    # "Accept" for one time; for several each button names its time.
    def accept_label(choice) = several? ? "Accept #{choice.label}" : "Accept"

    def decline_label = "Decline"

    # "Mon 14 Dec, 5:00 pm: No longer free", for a time that can't be picked any more.
    def gone_line(choice) = "#{choice.label}: #{NO_LONGER_FREE}"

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
      "The lesson stays on #{Copy.day_time(lesson.starts_at)}. #{Copy.first_name(lesson.coach_profile.user.name)} has been told."
    end

    # Also in the email about the request (Emails::Moved).
    def stays_line
      "If you don't answer by #{Copy.day_time(@request.answer_by)}, the lesson stays on #{Copy.day_time(@lesson.starts_at)}."
    end

    # Also asked by the lesson's page, whose own line about the card is then of the time it has now.
    def card_first_line
      return @card_first_line if defined?(@card_first_line)

      @card_first_line = CardFirst.line(@lesson, @user, @request.times, accepts: "you accept", now: @now)
    end

    private

    def series_change? = @request.scope != "this_lesson"

    def change_line
      return "Pick the time that suits you, or decline." if several?
      return "New time: #{Copy.day_time(@request.new_starts_at)}." unless series_change?

      ChangeLines.change(@request)
    end

    def late_line
      LateNewTime.line(@lesson, @user, @request.times.map(&:starts_at), accepts: "you accept", now: @now)
    end

    # With the weeks taken since the coach sent it.
    def week_lines
      Reschedules::ApplySeriesChange.look_again(@request, now: @now) if series_change?
      ChangeLines.weeks(@request)
    end
  end
end
