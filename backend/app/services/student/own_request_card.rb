module Student
  # On a lesson's page: the student's own request to move the lesson, which the coach hasn't
  # answered, with "Take back request" (spec, "Student side": decided 9 Dec 2026). The other parent
  # of the child sees it too, with who asked, and can take it back as well (Family).
  class OwnRequestCard
    attr_reader :request

    # The request waiting on the lesson that the login, or the other parent, made; or nil.
    def self.for(lesson, user, now:)
      return unless lesson.status == "confirmed" && lesson.starts_at > now

      request = lesson.reschedule_requests.where(status: "waiting").where.not(requested_by_id: lesson.coach_profile.user_id)
                      .includes(:requested_by, :reschedule_request_times, :reschedule_request_weeks).first
      new(request, user, now: now) if request
    end

    def initialize(request, user, now:)
      @request = request
      @user = user
      @now = now
      @lesson = request.lesson
      @own = request.requested_by_id == user.id
    end

    # "You", or the other parent's first name.
    def asker = @own ? "You" : Copy.first_name(@request.requested_by.name)

    def coach_first_name = Copy.first_name(@lesson.coach_profile.user.name)
    def title = series_change? ? "#{asker} asked to change the weekly lesson" : "#{asker} asked to move this lesson"
    def take_back_path = "/home/lessons/#{@lesson.id}/requests/#{@request.id}/take_back"
    def take_back_label = "Take back request"

    def lines
      waiting = "#{coach_first_name} hasn't answered yet. Until then the lesson stays on #{Copy.day_time(@lesson.starts_at)}."
      return [ ChangeLines.change(@request), *ChangeLines.weeks(@request), waiting, card_first_line ].compact if series_change?

      times = @request.times.map { Copy.day_time(_1.starts_at) }
      asked = times.size == 1 ? "New time: #{times.first}." : "The times #{@own ? 'you' : asker} offered: #{times.join('; ')}."
      [ asked, waiting, card_first_line ].compact
    end

    # As RequestCard#card_first_line.
    def card_first_line
      return @card_first_line if defined?(@card_first_line)

      @card_first_line = CardFirst.line(@lesson, @user, @request.times, accepts: "#{coach_first_name} accepts", now: @now)
    end

    def series_change? = @request.scope != "this_lesson"

    def self.taken_back_notice(lesson, own: true)
      "#{own ? 'Your' : 'The'} request is taken back. The lesson stays on #{Copy.day_time(lesson.starts_at)}."
    end
  end
end
