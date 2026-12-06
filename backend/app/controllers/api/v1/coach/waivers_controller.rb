module Api
  module V1
    module Coach
      # The coach gives credit back on a late cancellation or a weather report, or changes the amount
      # already given. Another coach's lesson, or an id that is no lesson, is not found.
      class WaiversController < CoachController
        # POST /api/v1/coach/lessons/:lesson_id/waiver
        def create
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          ::Waivers::Set.new(coach_profile, lesson, minutes: minutes_param, now: now).call
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload, now: now).call, status: :ok
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        # The minutes as sent; only a whole number counts (anything else is refused as invalid_amount).
        def minutes_param
          value = params.fetch(:minutes)
          value if value.is_a?(Integer)
        end
      end
    end
  end
end
