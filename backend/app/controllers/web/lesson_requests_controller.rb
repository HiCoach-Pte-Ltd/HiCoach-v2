module Web
  # The student answers the coach's request to move a lesson, from the lesson's page (spec,
  # "Rescheduling" and "Student side, 8 Dec 2026"). Only the login that pays for the lesson can;
  # anyone else's lesson, a request the student made themselves, or a request that doesn't exist is
  # "not found".
  class LessonRequestsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action -> { ask_for_number(lesson_path) }
    before_action :find_request

    # POST /home/lessons/:id/requests/:request_id/accept {starts_at}: the time picked, when several are offered.
    def accept
      ::Reschedules::Answer.new(@request, by: current_user, accept: true, now: Time.current, starts_at: picked_param).call
      flash[:notice] = ::Student::RequestCard.accepted_notice(@request, @lesson.reload)
      redirect_to lesson_path
    rescue Requests::Refused => e
      return redirect_to(lesson_path, notice: ::Student::RequestCard.accepted_notice(@request, @lesson.reload)) if answered?(e, "accepted")

      refused(e)
    end

    # POST /home/lessons/:id/requests/:request_id/decline
    def decline
      ::Reschedules::Answer.new(@request, by: current_user, accept: false, now: Time.current).call
      flash[:notice] = ::Student::RequestCard.declined_notice(@lesson.reload)
      redirect_to lesson_path
    rescue Requests::Refused => e
      return redirect_to(lesson_path, notice: ::Student::RequestCard.declined_notice(@lesson.reload)) if answered?(e, "declined")

      refused(e)
    end

    private

    # Sent again by the one who gave this same answer (a double tap): it is answered as the first time.
    def answered?(error, status)
      error.code == "not_waiting" && @request.reload.status == status && @request.answered_by_id == current_user.id
    end

    def refused(error)
      flash[:error] = error.message
      redirect_to lesson_path
    end

    def find_request
      return redirect_to("/home") unless current_user

      @lesson = ::Student::LessonPage.find(current_user, params[:id])
      @request = @lesson && @lesson.reschedule_requests.where(requested_by_id: @lesson.coach_profile.user_id).find_by(id: params[:request_id])
      not_found unless @request
    end

    # The time picked, or nil when none was sent or it can't be read.
    def picked_param
      value = params[:starts_at]
      Time.zone.iso8601(value) if value.is_a?(String) && value.present?
    rescue ArgumentError
      nil
    end

    def lesson_path = "/home/lessons/#{params[:id]}"
  end
end
