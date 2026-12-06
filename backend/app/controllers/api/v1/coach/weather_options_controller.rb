module Api
  module V1
    module Coach
      # The Report-weather sheet for one of the coach's lessons. Another coach's lesson, or an id that
      # is no lesson, is not found.
      class WeatherOptionsController < CoachController
        # GET /api/v1/coach/lessons/:lesson_id/weather_options
        def show
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          render json: ::Coach::WeatherOptions.new(coach_profile, lesson, now: Time.current).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
