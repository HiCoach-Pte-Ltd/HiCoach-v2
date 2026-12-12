module Web
  # A skipped week's page, hicoach.app/home/weeks/<id> (spec, "Picking another time for a skipped
  # week", 9 Dec 2026): the student picks one or more of the coach's free times for it, and the coach
  # accepts one. A week that isn't the login's, or can't have another time picked any more, is not found.
  class SkippedWeeksController < BaseController
    self.tab = :lessons
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action -> { ask_for_number(week_path) }
    before_action :find_week

    # GET /home/weeks/:id
    def show
      @page = ::Student::SkippedWeekPage.new(@week, current_user, now: Time.current)
    end

    # POST /home/weeks/:id {times: [ISO 8601], note}
    def create
      result = ::SkippedWeeks::Ask.new(current_user, @week, times: times_param, note: params[:note], now: Time.current).call
      lesson_path = "/home/lessons/#{result.lesson.id}"
      # The bank wants to approve a hold with them: that page first, then the lesson's own page.
      return redirect_to(payment_page_path(result.lesson.id, return_to: lesson_path)) if result.approve

      flash[:notice] = ::Student::SkippedWeekPage.sent_notice(result.lesson)
      redirect_to lesson_path
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to(e.code == "week_not_open" ? "/home" : week_path)
    end

    private

    def find_week
      return redirect_to("/home") unless current_user

      @week = ::SkippedWeeks.find(current_user, params[:id], now: Time.current)
      not_found unless @week
    end

    # The times ticked: a Time for each, nil for one that can't be read. A time ticked both among
    # the suggestions and on its day is one time.
    def times_param
      Array(params[:times]).first(50).map do |value|
        Time.zone.iso8601(value) if value.is_a?(String)
      rescue ArgumentError
        nil
      end.uniq
    end

    def week_path = "/home/weeks/#{params[:id]}"
  end
end
