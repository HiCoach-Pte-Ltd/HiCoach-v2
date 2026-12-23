module Web
  # Where Google sends a coach or student back after its "allow HiCoach" page, on this backend:
  # /calendar/google/return?code&state (or ?error when they said no). Google's page can be opened by
  # someone other than whoever asked for it, so the calendar is connected only for the person who asked:
  # - Started on hicoach.app: here, when this browser is signed in as them.
  # - Started in the app: nothing is connected here. Google's answer goes on to the app, sealed
  #   (GoogleCalendar.finish_code), and the app finishes with its own sign-in.
  # A coach goes to the coach app's calendar screen, a student (anyone without a coach profile) to their
  # Google Calendar page (/account/calendar) or the app's screen for it; each puts the result in words:
  #   connected (connected_soon or connected_left when the account it replaced still has lessons), cancelled (they said no on Google's page), not_allowed (they unticked a box),
  #   expired (the link was older than 15 minutes, or not ours), other_login (this browser isn't signed
  #   in as whoever asked) or unavailable.
  # Someone who started in the phone app goes to a small page that opens the app again (#phone): a
  # coach at the coach's calendar screen, a student at the student's.
  class GoogleCalendarsController < BaseController
    # Both addresses carry something of Google's answer.
    before_action { response.headers["Referrer-Policy"] = "no-referrer" }

    def finish
      state = params[:state]
      if GoogleCalendar.on?
        @on_web = GoogleCalendar.user_for(state, web: true)
        @in_app = GoogleCalendar.user_for(state)
      end
      answer = result
      sealed = GoogleCalendar.finish_code(state, params[:code].to_s) if answer == :finish_in_app
      return redirect_to(GoogleCalendar.phone_page(answer, state, finish_code: sealed)) if GoogleCalendar.from_phone?(state)
      if @in_app
        return redirect_to(GoogleCalendar.app_url(answer, student: GoogleCalendar.student?(@in_app), finish_code: sealed), allow_other_host: true)
      end

      # A note that has run out names nobody; the browser's own sign-in still says who is back, and
      # with neither, the note's "student." does.
      back = current_user || @on_web
      student = back ? GoogleCalendar.student?(back) : GoogleCalendar.student_state?(state)
      return redirect_to("#{::Student::CalendarPage::PATH}?calendar=#{answer}") if student

      redirect_to GoogleCalendar.app_url(answer), allow_other_host: true
    end

    # GET /calendar/google/phone?finish_code= (or ?calendar=cancelled)(&for=student): opens the phone app at
    # the calendar screen by itself, with a button for a phone's browser that won't. A page of its own, so
    # Google's own code is not in its address and reloading it is harmless.
    def phone
      code = params[:finish_code].to_s[/\A[\w=-]+\z/]
      @finishing = code.present?
      result = GoogleCalendar::RESULTS.include?(params[:calendar]) ? params[:calendar] : "unavailable"
      @app_url = GoogleCalendar.phone_url(result, student: params[:for] == "student", finish_code: code)
    end

    private

    def result
      return "unavailable" unless GoogleCalendar.on?
      return "expired" unless @on_web || @in_app
      return "cancelled" if params[:error].present? || params[:code].blank?
      return :finish_in_app if @in_app
      return "other_login" unless current_user == @on_web

      GoogleCalendar.connect(@on_web, code: params[:code].to_s, now: Time.current)
    end
  end
end
