module Api
  module V1
    module Coach
      # The coach chooses whether to teach a lesson whose card hold was lost close to it. Another
      # coach's lesson, or an id that is no lesson, is not found.
      class LostHoldsController < CoachController
        # POST /api/v1/coach/lessons/:lesson_id/lost_hold/agree: teaches it anyway.
        def agree = answer(true)

        # POST /api/v1/coach/lessons/:lesson_id/lost_hold/decline: calls it off.
        def decline = answer(false)

        private

        def answer(teach)
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          once(done: -> { sent_again.lost_hold?(lesson, teach: teach) }) do
            ::Payments::AnswerLostHold.new(lesson, teach: teach, by: coach_profile.user, now: now).call
          end
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload, now: now).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
