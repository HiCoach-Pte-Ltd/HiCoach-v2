module Web
  # The student answers the coach's request to move a lesson, from the lesson's page (spec,
  # "Rescheduling" and "Student side, 8 Dec 2026"). Only the login that pays for the lesson can;
  # anyone else's lesson, a request the student made themselves, or a request that doesn't exist is
  # "not found".
  class LessonRequestsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action -> { ask_for_number(lesson_path) }
    before_action :find_request

    # POST /home/lessons/:id/requests/:request_id/accept {starts_at, shown}: the time picked, when several are offered, and what its button said.
    def accept
      once(done: -> { sent_again.reschedule_answer?(@request, accept: true, starts_at: picked_param) }) do
        ::Reschedules::Answer.new(@request, by: current_user, accept: true, now: Time.current, starts_at: picked_param,
                                                                    shown: text_param(:shown)).call
      end
      flash[:notice] = ::Student::RequestCard.accepted_notice(@request, @lesson.reload)
      redirect_to lesson_path
    rescue Requests::Refused => e
      refused(e)
    end

    # POST /home/lessons/:id/requests/:request_id/decline
    def decline
      once(done: -> { sent_again.reschedule_answer?(@request, accept: false) }) do
        ::Reschedules::Answer.new(@request, by: current_user, accept: false, now: Time.current).call
      end
      flash[:notice] = ::Student::RequestCard.declined_notice(@lesson.reload)
      redirect_to lesson_path
    rescue Requests::Refused => e
      refused(e)
    end

    private

    def refused(error)
      flash[:error] = error.message
      redirect_to lesson_path
    end

    def find_request
      return go_sign_in unless current_user

      @lesson = ::Student::LessonPage.find(current_user, params[:id])
      @request = @lesson && @lesson.reschedule_requests.where(requested_by_id: @lesson.coach_profile.user_id).find_by(id: params[:request_id])
      not_yours("request") unless @request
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
