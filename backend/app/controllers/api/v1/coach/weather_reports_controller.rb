module Api
  module V1
    module Coach
      # The coach reports that weather stopped one of their lessons, at one of the times the sheet
      # offers, or answers a student's weather report. Another coach's lesson, or an id that is no
      # lesson, is not found.
      class WeatherReportsController < CoachController
        # POST /api/v1/coach/lessons/:lesson_id/weather_report
        def create
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          once(done: -> { sent_again.weather_report?(lesson, stopped_at: stopped_at_param) }) do
            ::Weather::Report.new(coach_profile, lesson, stopped_at: stopped_at_param, now: now).call
          end
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload, now: now).call, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # POST /api/v1/coach/lessons/:lesson_id/weather_report/agree: agrees to the student's report.
        def agree = answer(true)

        # POST /api/v1/coach/lessons/:lesson_id/weather_report/decline: says no to it.
        def decline = answer(false)

        private

        def answer(agree)
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          once(done: -> { sent_again.weather_answer?(lesson, agree: agree) }) do
            ::Weather::AnswerStudentReport.new(lesson, agree: agree, now: now, by: coach_profile.user).call
          end
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload, now: now).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # The time as sent; nil when it is not an ISO 8601 time (the service then refuses it as invalid_time).
        def stopped_at_param
          value = params.fetch(:stopped_at)
          (Time.zone.iso8601(value) rescue nil) if value.is_a?(String)
        end
      end
    end
  end
end
