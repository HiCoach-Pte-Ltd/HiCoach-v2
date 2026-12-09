module Web
  # Where Google sends a coach or student back after its "allow HiCoach" page, on this backend:
  # /calendar/google/return?code&state (or ?error when they said no). A coach is then sent on to
  # the coach app's calendar screen with the result, and a student (anyone without a coach profile)
  # to their Google Calendar page (/account/calendar); each puts the result in words:
  #   connected, cancelled (they said no on Google's page), not_allowed (they unticked a box),
  #   expired (the link was older than 15 minutes, or not ours) or unavailable.
  class GoogleCalendarsController < ActionController::Base
    def finish
      response.headers["Referrer-Policy"] = "no-referrer"
      @user = GoogleCalendar.on? ? GoogleCalendar.user_for(params[:state]) : nil
      return redirect_to("#{::Student::CalendarPage::PATH}?calendar=#{result}") if @user && !@user.coach_profile

      redirect_to GoogleCalendar.app_url(result), allow_other_host: true
    end

    private

    def result
      return "unavailable" unless GoogleCalendar.on?
      return "expired" unless @user
      return "cancelled" if params[:error].present? || params[:code].blank?

      GoogleCalendar::Connect.new(@user, code: params[:code].to_s, now: Time.current).call
    end
  end
end
