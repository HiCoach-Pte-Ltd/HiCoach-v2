module Web
  # Where Google sends a coach back after its "allow HiCoach" page, on this backend:
  # /calendar/google/return?code&state (or ?error when they said no). The coach is then sent on to
  # the coach app's calendar screen with the result, which the app puts in words:
  #   connected, cancelled (they said no on Google's page), not_allowed (they unticked a box),
  #   expired (the link was older than 15 minutes, or not ours) or unavailable.
  class GoogleCalendarsController < ActionController::Base
    def finish
      response.headers["Referrer-Policy"] = "no-referrer"
      redirect_to GoogleCalendar.app_url(result), allow_other_host: true
    end

    private

    def result
      return "unavailable" unless GoogleCalendar.on?

      user = GoogleCalendar.user_for(params[:state])
      return "expired" unless user&.coach_profile
      return "cancelled" if params[:error].present? || params[:code].blank?

      GoogleCalendar::Connect.new(user, code: params[:code].to_s, now: Time.current).call
    end
  end
end
