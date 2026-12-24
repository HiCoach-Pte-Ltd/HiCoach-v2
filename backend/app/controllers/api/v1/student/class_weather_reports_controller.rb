module Api
  module V1
    module Student
      # Reporting weather on a group class in the app: the service and sentences of hicoach.app/home/classes/<place
      # id>/weather (Web::ClassWeatherReportsController), by the class's id and learner_id. Whoever can change the
      # place can (Family); anyone else's, and one given up, is "not found". One that can't be reported now is refused
      # (not_reportable).
      class ClassWeatherReportsController < StudentController
        before_action :find_place
        rescue_from(::Requests::Refused) { |e| render_error(e.http_status, e.code, e.message) }

        # GET /api/v1/student/group_classes/:id/weather {learner_id}
        def show
          ::Student::ClassWeatherPage.check_open!(@place, now: Time.current)
          render json: ::Student::App::ClassWeatherScreen.new(@place, current_user, now: Time.current).call
        end

        # POST /api/v1/student/group_classes/:id/weather {learner_id, stopped_at: one of the choices, during the class}
        def create
          stopped_at = ::Student::WeatherPage.stopped_at_sent(params[:stopped_at])
          once(done: -> { sent_again.weather?(@place, stopped_at: stopped_at) }) do
            ::Weather::StudentReport.new(current_user, @place, stopped_at: stopped_at, now: Time.current).call
          end
          group_class = GroupClass.find(@place.group_class_id)
          render json: { notice: ::Student::ClassWeatherPage.done_notice(@place),
                         group_class: ::Student::App::ClassScreen.new(group_class, current_user, now: Time.current).call }
        end

        private

        def find_place
          @place = Family.places(current_user).confirmed.includes(:learner, group_class: { coach_profile: :user })
                         .find_by(group_class_id: params[:id], learner_id: params[:learner_id])
          not_found unless @place
        end
      end
    end
  end
end
