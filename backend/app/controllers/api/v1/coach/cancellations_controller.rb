module Api
  module V1
    module Coach
      # The coach cancels one of their lessons (reason weather, student_asked or other, with an optional
      # detail and typed note for the last two; scope this_lesson or, for a series lesson, all_later), after a preview of what
      # will happen. A lesson link the student has not accepted takes no reason: it is withdrawn. Another
      # coach's lesson, or an id that is no lesson, is not found.
      class CancellationsController < CoachController
        before_action :find_lesson

        # GET /api/v1/coach/lessons/:lesson_id/cancellation_preview
        def preview
          render json: ::Coach::CancellationPreview.new(coach_profile, @lesson, reason: text_param(:reason), scope: scope_param,
                                                                              now: Time.current).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # POST /api/v1/coach/lessons/:lesson_id/cancellation
        def create
          now = Time.current
          asked = { reason: text_param(:reason), scope: scope_param, note: text_param(:note), detail: text_param(:detail) }
          once(done: -> { sent_again.cancellation?(@lesson, **asked) }) do
            ::Lessons::CancelByCoach.new(coach_profile, @lesson, **asked, shown: text_param(:shown), now: now).call
          end
          render json: ::Coach::LessonDetails.new(coach_profile, @lesson.reload, now: now).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def find_lesson
          @lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          render_error(:not_found, "not_found", Copy.refusal("not_found")) unless @lesson
        end

        # this_lesson when absent.
        def scope_param
          params.fetch(:scope, "this_lesson").to_s
        end
      end
    end
  end
end
