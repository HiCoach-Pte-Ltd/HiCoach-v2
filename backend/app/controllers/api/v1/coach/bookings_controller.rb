module Api
  module V1
    module Coach
      # The coach accepts or declines a booking. Another coach's lesson, or an id that is no lesson,
      # is not found; a lesson that isn't waiting for the coach is refused (409 not_waiting),
      # unless the coach gave this same answer already.
      class BookingsController < CoachController
        before_action :find_lesson

        def accept
          result = once(done: -> { sent_again.booking?(@lesson, accept: true, starts_at: picked_param) }) do
            ::Requests::AcceptBooking.new(coach_profile, @lesson, now: Time.current, starts_at: picked_param).call
          end
          render_requests_after_answer(result&.declined_names || [])
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        def decline
          once(done: -> { sent_again.booking?(@lesson, accept: false) }) do
            ::Requests::DeclineBooking.new(coach_profile, @lesson, now: Time.current).call
          end
          render_requests_after_answer([])
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        # The time picked, for a booking offering several (another time for a skipped week).
        def picked_param
          value = params[:starts_at]
          Time.zone.iso8601(value) if value.is_a?(String)
        rescue ArgumentError
          nil
        end

        def find_lesson
          @lesson = Lesson.find_by(id: params[:id], coach_profile: coach_profile)
          render_error(:not_found, "not_found", Copy.refusal("not_found")) unless @lesson
        end
      end
    end
  end
end
