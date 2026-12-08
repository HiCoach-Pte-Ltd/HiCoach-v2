module Student
  # On a lesson's page: the student's own request to move the lesson, which the coach hasn't
  # answered, with "Take back request" (spec, "Student side": decided 9 Dec 2026).
  class OwnRequestCard
    attr_reader :request

    # The login's own request waiting on the lesson, or nil.
    def self.for(lesson, user, now:)
      return unless lesson.status == "confirmed" && lesson.starts_at > now

      request = lesson.reschedule_requests.where(status: "waiting", requested_by_id: user.id).includes(:reschedule_request_times, :reschedule_request_weeks).first
      new(request) if request
    end

    def initialize(request)
      @request = request
      @lesson = request.lesson
    end

    def coach_first_name = Copy.first_name(@lesson.coach_profile.user.name)
    def title = series_change? ? "You asked to change the weekly lesson" : "You asked to move this lesson"
    def take_back_path = "/home/lessons/#{@lesson.id}/requests/#{@request.id}/take_back"
    def take_back_label = "Take back request"

    def lines
      waiting = "#{coach_first_name} hasn't answered yet. Until then the lesson stays at #{Copy.day_time(@lesson.starts_at)}."
      return [ ChangeLines.change(@request), *ChangeLines.weeks(@request), waiting ] if series_change?

      times = @request.times.map { Copy.day_time(_1.starts_at) }
      asked = times.size == 1 ? "New time: #{times.first}." : "The times you offered: #{times.join('; ')}."
      [ asked, waiting ]
    end

    def series_change? = @request.scope != "this_lesson"

    def self.taken_back_notice(lesson)
      "Your request is taken back. The lesson stays at #{Copy.day_time(lesson.starts_at)}."
    end
  end
end
