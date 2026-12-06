module Api
  module V1
    module Coach
      # The coach accepts or declines a student's reschedule request. A request on another coach's
      # lesson, the coach's own proposal (the student answers that), or an id that is no request, is
      # not found. Only this_lesson requests are answered here for now; a series change (until,
      # all_later) is not found until Task 10.
      class RescheduleRequestsController < CoachController
        before_action :find_request

        def accept
          answer(accept: true)
        end

        def decline
          answer(accept: false)
        end

        private

        def answer(accept:)
          service = ::Reschedules::Answer.new(@request, by: current_user, accept: accept, now: Time.current)
          service.call
          render_requests_after_answer(service.declined_names)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        def find_request
          @request = RescheduleRequest.joins(:lesson).where(lessons: { coach_profile_id: coach_profile.id })
                                      .where.not(requested_by_id: current_user.id)
                                      .find_by(id: params[:id], scope: "this_lesson")
          render_error(:not_found, "not_found", Copy.refusal("request_not_found")) unless @request
        end
      end
    end
  end
end
