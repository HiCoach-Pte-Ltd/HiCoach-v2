module Api
  module V1
    module Coach
      # The coach records that the student didn't show up, or takes it back. Another coach's lesson, or
      # an id that is no lesson, is not found.
      class StudentNoShowsController < CoachController
        # POST /api/v1/coach/lessons/:lesson_id/student_no_show
        def create = change { |lesson, now| ::StudentNoShows.record(lesson, now: now) }

        # DELETE /api/v1/coach/lessons/:lesson_id/student_no_show
        def destroy = change { |lesson, now| ::StudentNoShows.undo(lesson, now: now) }

        private

        def change
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          yield lesson, now
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload, now: now).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
