module Web
  # The student, or a parent, reports weather on a group class for one of their places: a lesson's page and rules
  # (WeatherReportsController). The coach's yes counts for everybody in the class. Whoever can change the place can
  # (Family); anyone else's place, and one given up, is "not found".
  class ClassWeatherReportsController < BaseController
    self.tab = :lessons
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action -> { ask_for_number("/home/classes/#{params[:id]}/weather") }
    before_action :find_place

    # GET /home/classes/:id/weather
    def show
      return redirect_to(class_path) unless ::Weather::StudentReport.open?(@place, now: Time.current)

      @page = ::Student::ClassWeatherPage.new(@place, now: Time.current)
      render "web/weather_reports/show"
    end

    # POST /home/classes/:id/weather {stopped_at: ISO 8601, during the class}
    def create
      stopped_at = ::Student::WeatherPage.stopped_at_sent(params[:stopped_at])
      once(done: -> { sent_again.weather?(@place, stopped_at: stopped_at) }) do
        ::Weather::StudentReport.new(current_user, @place, stopped_at: stopped_at, now: Time.current).call
      end
      flash[:notice] = ::Student::ClassWeatherPage.done_notice(@place, phone: told_on_phone?)
      redirect_to class_path
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to(e.code == "invalid_time" ? "/home/classes/#{@place.id}/weather" : class_path)
    end

    private

    def find_place
      return go_sign_in unless current_user

      @place = Family.places(current_user).confirmed.includes(:learner, group_class: { coach_profile: :user }).find_by(id: params[:id])
      not_found unless @place
    end

    def class_path = ::Student::ClassNoShowPage.class_path(@place)
  end
end
