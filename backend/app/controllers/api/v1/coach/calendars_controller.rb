module Api
  module V1
    module Coach
      # The coach's Google Calendar (spec, "Google Calendar sync", 9 Dec 2026): connecting it, the
      # calendars whose busy times block lesson times, and disconnecting.
      class CalendarsController < CoachController
        # GET /api/v1/coach/calendar
        def show
          render json: ::Coach::CalendarPage.new(current_user).call
        end

        # POST /api/v1/coach/calendar/connect {from} -> {url}: Google's page, where the coach says yes.
        # Google then sends them to /calendar/google/return (Web::GoogleCalendarsController). from
        # "phone": they are in the phone app, and are brought back to it.
        def connect
          unless GoogleCalendar.on?
            return render_error(:service_unavailable, "calendar_off", Copy.refusal("calendar_off"))
          end

          render json: { url: GoogleCalendar.client.auth_url(state: GoogleCalendar.state_for(current_user, phone: params[:from] == "phone"),
                                                             redirect_uri: GoogleCalendar.return_url) }
        end

        # PATCH /api/v1/coach/calendar {blocking_ids}: the calendars whose busy times block lesson
        # times. Busy times are read again at once.
        def update
          connection = current_user.calendar_connections.order(:created_at).last
          return render_error(:not_found, "not_found", Copy.refusal("calendar_not_connected")) unless connection

          ids = Array(params[:blocking_ids]).map(&:to_s)
          known = connection.calendars.map { _1["id"] }
          raise ::Requests::Refused.new("calendar_pick", Copy.refusal("calendar_pick")) unless (ids - known).empty?

          connection.update!(blocking_ids: ids.uniq)
          read_busy_times(connection)
          render json: ::Coach::CalendarPage.new(current_user).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # DELETE /api/v1/coach/calendar
        def destroy
          GoogleCalendar::Disconnect.new(current_user).call
          render json: ::Coach::CalendarPage.new(current_user).call
        end

        private

        # Google not answering now doesn't undo the choice: the next reading (every 15 minutes) uses it.
        def read_busy_times(connection)
          return unless GoogleCalendar.on? && !connection.access_lost?

          GoogleCalendar::BusyTimes.new(connection, now: Time.current).call
        rescue GoogleCalendar::Unavailable, GoogleCalendar::AccessLost => e
          Rails.logger.warn("Busy times not read after a change: #{e.message}")
        end
      end
    end
  end
end
