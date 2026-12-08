module Web
  # The student asks to move a lesson, and can take the request back while the coach hasn't
  # answered (spec, "Rescheduling" and "Student side, 8 Dec 2026"). Only the login that pays for the
  # lesson can; anyone else's lesson is "not found".
  class LessonMovesController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action -> { ask_for_number(lesson_path) }
    before_action :find_lesson

    # GET /home/lessons/:id/move: the coach's free times to pick from.
    def show
      return redirect_to(lesson_path) unless ::Reschedules::Ask.open?(@lesson, now: Time.current)

      @move = ::Student::MovePage.new(@lesson, now: Time.current)
    end

    # POST /home/lessons/:id/move {times: [ISO 8601], note}
    def create
      ::Reschedules::Ask.new(current_user, @lesson, times: times_param, note: params[:note], now: Time.current).call
      flash[:notice] = ::Student::MovePage.sent_notice(@lesson)
      redirect_to lesson_path
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to(e.code == "slot_not_offered" ? "#{lesson_path}/move" : lesson_path)
    end

    # POST /home/lessons/:id/requests/:request_id/take_back
    def take_back
      request = @lesson.reschedule_requests.where(requested_by_id: current_user.id).find_by(id: params[:request_id])
      return not_found unless request

      ::Reschedules::TakeBack.new(request, by: current_user, now: Time.current).call
      flash[:notice] = ::Student::OwnRequestCard.taken_back_notice(@lesson)
      redirect_to lesson_path
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to lesson_path
    end

    private

    def find_lesson
      return redirect_to("/home") unless current_user

      @lesson = ::Student::LessonPage.find(current_user, params[:id])
      not_found unless @lesson
    end

    # The times ticked: a Time for each, nil for one that can't be read.
    def times_param
      Array(params[:times]).first(50).map do |value|
        Time.zone.iso8601(value) if value.is_a?(String)
      rescue ArgumentError
        nil
      end
    end

    def lesson_path = "/home/lessons/#{params[:id]}"
  end
end
