module Web
  # The student, or a parent, reports weather on a lesson (spec, "Weather reports, coach no-show and
  # contests", Joshua, 10 Dec 2026). Whoever can change the lesson can (Family); anyone else's lesson
  # is "not found".
  class WeatherReportsController < BaseController
    self.tab = :lessons
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action -> { ask_for_number(lesson_path) }
    before_action :find_lesson

    # GET /home/lessons/:id/weather
    def show
      return redirect_to(lesson_path) unless ::Weather::StudentReport.open?(@lesson, now: Time.current)

      @page = ::Student::WeatherPage.new(@lesson, now: Time.current)
    end

    # POST /home/lessons/:id/weather {stopped_at: ISO 8601, during the lesson}
    def create
      ::Weather::StudentReport.new(current_user, @lesson, stopped_at: stopped_at_param, now: Time.current).call
      flash[:notice] = ::Student::WeatherPage.done_notice(@lesson)
      redirect_to lesson_path
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to(e.code == "invalid_time" ? "#{lesson_path}/weather" : lesson_path)
    end

    private

    def find_lesson
      return redirect_to("/home") unless current_user

      @lesson = ::Student::LessonPage.find(current_user, params[:id])
      not_found unless @lesson
    end

    # The time picked; nil when none was sent or it can't be read.
    def stopped_at_param
      value = params[:stopped_at]
      Time.zone.iso8601(value) if value.is_a?(String)
    rescue ArgumentError
      nil
    end

    def lesson_path = "/home/lessons/#{params[:id]}"
  end
end
