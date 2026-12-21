module Web
  # Where Google sends a coach or student back after its "allow HiCoach" page, on this backend:
  # /calendar/google/return?code&state (or ?error when they said no). A coach is then sent on to
  # the coach app's calendar screen with the result, and a student (anyone without a coach profile)
  # to their Google Calendar page (/account/calendar); each puts the result in words:
  #   connected, cancelled (they said no on Google's page), not_allowed (they unticked a box),
  #   expired (the link was older than 15 minutes, or not ours) or unavailable.
  # Someone who started in the phone app goes to a small page that opens the app again (#phone): a
  # coach at the coach's calendar screen, a student at the student's.
  class GoogleCalendarsController < BaseController
    def finish
      response.headers["Referrer-Policy"] = "no-referrer"
      @user = GoogleCalendar.on? ? GoogleCalendar.user_for(params[:state]) : nil
      return redirect_to(GoogleCalendar.phone_page(result, params[:state])) if GoogleCalendar.from_phone?(params[:state])
      # A note that has run out names nobody; the browser's own sign-in still says who is back, and
      # with neither, the note's "student." does.
      back = @user || current_user
      student = back ? GoogleCalendar.student?(back) : GoogleCalendar.student_state?(params[:state])
      return redirect_to("#{::Student::CalendarPage::PATH}?calendar=#{result}") if student

      redirect_to GoogleCalendar.app_url(result), allow_other_host: true
    end

    # GET /calendar/google/phone?calendar=connected(&for=student): opens the phone app at the calendar
    # screen by itself, with a button for a phone's browser that won't. A page of its own, so Google's
    # code is not in its address and reloading it is harmless.
    def phone
      result = GoogleCalendar::RESULTS.include?(params[:calendar]) ? params[:calendar] : "unavailable"
      @connected = result == "connected"
      @app_url = GoogleCalendar.phone_url(result, student: params[:for] == "student")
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
