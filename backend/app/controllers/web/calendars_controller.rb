module Web
  # "Google Calendar" for students and parents, hicoach.app/account/calendar (Joshua, 10 Dec 2026):
  # connecting it (Google's "allow HiCoach" page, then back here through
  # Web::GoogleCalendarsController) and disconnecting; with Apple Calendar on, on their iPhone, turning it
  # off (PhoneCalendars.turn_off, as the app's DELETE /api/v1/calendar/phone). Signed out, the page shows
  # the sign-in buttons.
  class CalendarsController < BaseController
    self.tab = :account
    PATH = ::Student::CalendarPage::PATH

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }, only: %i[connect disconnect turn_off]

    before_action -> { redirect_to(PATH) unless current_user }, except: :show

    # GET /account/calendar?calendar=connected
    def show
      @page = ::Student::CalendarPage.new(current_user) if current_user
      @result = ::Student::CalendarPage.result_line(params[:calendar])
    end

    # POST /account/calendar/connect: on to Google's page.
    def connect
      return redirect_to("#{PATH}?calendar=unavailable") unless GoogleCalendar.on?

      redirect_to GoogleCalendar.connect_url(current_user, web: true), allow_other_host: true
    end

    # POST /account/calendar/disconnect
    def disconnect
      flash[:notice] = ::Student::CalendarPage::DISCONNECTED.fetch(GoogleCalendar::Disconnect.new(current_user).call)
      redirect_to PATH
    end

    # POST /account/calendar/turn_off: Apple Calendar off, for the signed-in person only.
    def turn_off
      PhoneCalendars.turn_off(current_user)
      flash[:notice] = ::PhoneCalendars::Section::TURNED_OFF
      redirect_to PATH
    end
  end
end
