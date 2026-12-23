# Google's page, for a coach's calendar screen in the app and a student's: POST .../calendar/connect.
module ConnectsGoogleCalendar
  # {from, finishes} -> {url}: Google's page, where the person says yes. Google then sends them to
  # /calendar/google/return (Web::GoogleCalendarsController), which brings them back to the app, and the app
  # finishes with POST /api/v1/calendar/google/finish. finishes: true says this app does that; an older app
  # is asked to update, as it can't. from "phone": they are in the phone app, and are brought back to it.
  def connect
    return render_error(:service_unavailable, "calendar_off", Copy.refusal("calendar_off")) unless GoogleCalendar.on?
    return render_error(:conflict, "calendar_update", Copy.refusal("calendar_update")) unless params[:finishes].to_s == "true"

    render json: { url: GoogleCalendar.connect_url(current_user, phone: params[:from] == "phone") }
  end

  private

  # Disconnects, and says what became of the coming lessons: lessons_left when they may still be in the calendar.
  def disconnected
    lessons = GoogleCalendar::Disconnect.new(current_user).call
    { notice: ::Student::CalendarPage::DISCONNECTED.fetch(lessons), lessons_left: lessons != "gone" }
  end
end
