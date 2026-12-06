module Api
  module V1
    module Coach
      # The coach reports that weather stopped one of their lessons, at one of the times the sheet
      # offers. Another coach's lesson, or an id that is no lesson, is not found.
      class WeatherReportsController < CoachController
        # POST /api/v1/coach/lessons/:lesson_id/weather_report
        def create
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          ::Weather::Report.new(coach_profile, lesson, stopped_at: stopped_at_param, now: now).call
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload, now: now).call, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        # The time as sent; nil when it is not an ISO 8601 time (the service then refuses it as invalid_time).
        def stopped_at_param
          value = params.fetch(:stopped_at)
          (Time.zone.iso8601(value) rescue nil) if value.is_a?(String)
        end
      end
    end
  end
end
