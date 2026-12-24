module Api
  module V1
    module Coach
      # The coach answers a student's report that they didn't show up. Another coach's lesson, or an
      # id that is no lesson, is not found.
      class NoShowReportsController < CoachController
        # POST /api/v1/coach/lessons/:lesson_id/no_show_report/agree: the coach wasn't there.
        def agree = answer(true)

        # POST /api/v1/coach/lessons/:lesson_id/no_show_report/decline: the lesson went ahead.
        def decline = answer(false)

        private

        def answer(agree)
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          once(done: -> { sent_again.no_show_answer?(lesson, agree: agree) }) do
            ::NoShows::Answer.new(lesson, agree: agree, now: now, by: coach_profile.user).call
          end
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload, now: now).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
