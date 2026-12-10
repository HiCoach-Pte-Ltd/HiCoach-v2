module Api
  module V1
    module Coach
      # The coach disagrees about a lesson, or answers the student who does. Another coach's lesson,
      # or an id that is no lesson, is not found.
      class DisagreementsController < CoachController
        # POST /api/v1/coach/lessons/:lesson_id/disagreement {text}
        def create
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          ::Disagreements::Write.new(lesson, user: coach_profile.user, side: "coach", text: params[:text], now: now).call
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload, now: now).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
