module Api
  module V1
    module Student
      # Reporting weather on a lesson in the app (piece A10, 1; spec, "Weather reports, coach no-show and
      # contests"): the service and sentences of hicoach.app/home/lessons/<id>/weather (Web::WeatherReportsController).
      # Whoever can change the lesson can (Family); any other lesson, and a booking that became a group class, is
      # "not found". A lesson of the family's that can't be reported now is refused (not_reportable).
      class WeatherReportsController < StudentController
        before_action :find_lesson
        rescue_from(::Requests::Refused) { |e| render_error(e.http_status, e.code, e.message) }

        # GET /api/v1/student/lessons/:id/weather
        def show
          ::Student::WeatherPage.check_open!(@lesson, now: Time.current)
          render json: ::Student::App::WeatherScreen.new(@lesson, current_user, now: Time.current).call
        end

        # POST /api/v1/student/lessons/:id/weather {stopped_at: ISO 8601, one of the choices, during the lesson}
        def create
          stopped_at = ::Student::WeatherPage.stopped_at_sent(params[:stopped_at])
          once(done: -> { sent_again.weather?(@lesson, stopped_at: stopped_at) }) do
            ::Weather::StudentReport.new(current_user, @lesson, stopped_at: stopped_at, now: Time.current).call
          end
          render json: ::Student::App::WeatherScreen.sent(@lesson, current_user, now: Time.current)
        end

        private

        def find_lesson
          @lesson = ::Student::LessonPage.find(current_user, params[:id])
          not_found if @lesson.nil? || @lesson.status == "class_made"
        end
      end
    end
  end
end
