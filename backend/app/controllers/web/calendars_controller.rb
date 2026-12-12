module Web
  # "Google Calendar" for students and parents, hicoach.app/account/calendar (Joshua, 10 Dec 2026):
  # connecting it (Google's "allow HiCoach" page, then back here through
  # Web::GoogleCalendarsController) and disconnecting. Signed out, the page shows the sign-in buttons.
  class CalendarsController < BaseController
    self.tab = :account
    PATH = ::Student::CalendarPage::PATH

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }, only: %i[connect disconnect]

    before_action -> { redirect_to(PATH) unless current_user }, except: :show

    # GET /account/calendar?calendar=connected
    def show
      @page = ::Student::CalendarPage.new(current_user) if current_user
      @result = ::Student::CalendarPage.result_line(params[:calendar])
    end

    # POST /account/calendar/connect: on to Google's page.
    def connect
      return redirect_to("#{PATH}?calendar=unavailable") unless GoogleCalendar.on?

      url = GoogleCalendar.client.auth_url(state: GoogleCalendar.state_for(current_user), redirect_uri: GoogleCalendar.return_url)
      redirect_to url, allow_other_host: true
    end

    # POST /account/calendar/disconnect
    def disconnect
      GoogleCalendar::Disconnect.new(current_user).call
      flash[:notice] = "Google Calendar disconnected."
      redirect_to PATH
    end
  end
end
