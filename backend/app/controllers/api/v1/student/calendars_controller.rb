module Api
  module V1
    module Student
      # "Google Calendar" in the app (piece A9, 5; spec, "The student's Google Calendar"): hicoach.app/account/calendar
      # (Web::CalendarsController) with its services and sentences. The connection is the login's own, as on
      # hicoach.app: a coach's login has the one its coach screen shows.
      class CalendarsController < StudentController
        # GET /api/v1/student/calendar?calendar=connected: the screen, with the result Google's return brought
        # back to the app put in words.
        def show
          render json: screen(params[:calendar]).call
        end

        # POST /api/v1/student/calendar/connect {from} -> {url}: Google's page, where the person says yes. Google
        # then sends them to /calendar/google/return (Web::GoogleCalendarsController). from "phone": they are
        # in the phone app, and are brought back to it at the student's screen (a coach at the coach's).
        def connect
          unless GoogleCalendar.on?
            return render_error(:service_unavailable, "calendar_off", Copy.refusal("calendar_off"))
          end

          render json: { url: GoogleCalendar.connect_url(current_user, phone: params[:from] == "phone") }
        end

        # DELETE /api/v1/student/calendar
        def destroy
          GoogleCalendar::Disconnect.new(current_user).call
          render json: { notice: ::Student::CalendarPage::DISCONNECTED, screen: screen(nil).call }
        end

        private

        def screen(result) = ::Student::App::CalendarScreen.new(current_user, result: result, sign_in: current_sign_in)
      end
    end
  end
end
