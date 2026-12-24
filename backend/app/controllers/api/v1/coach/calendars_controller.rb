module Api
  module V1
    module Coach
      # The coach's Google Calendar (spec, "Google Calendar sync", 9 Dec 2026): connecting it, the
      # calendars whose busy times block lesson times, and disconnecting.
      class CalendarsController < CoachController
        include ConnectsGoogleCalendar

        # GET /api/v1/coach/calendar
        def show
          render json: page
        end

        # PATCH /api/v1/coach/calendar {blocking_ids, changed}: the calendars whose busy times block lesson
        # times. changed: the ones the coach ticked or unticked; the others stay as they are now, as another
        # phone may have changed them since (not sent: all). Busy times are read again at once.
        def update
          connection = current_user.calendar_connections.google.order(:created_at).last
          return render_error(:not_found, "not_found", Copy.refusal("calendar_not_connected")) unless connection

          ids = Array(params[:blocking_ids]).map(&:to_s)
          connection.with_lock do
            if params[:changed].is_a?(Array)
              changed = params[:changed].map(&:to_s)
              kept = connection.blocking_calendar_ids - changed
              ids = kept | (ids & changed)
            end
            known = connection.calendars.map { _1["id"] }
            raise ::Requests::Refused.new("calendar_pick", Copy.refusal("calendar_pick")) unless (ids - known).empty?

            connection.update!(blocking_ids: ids.uniq)
          end
          read_busy_times(connection)
          render json: page
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # DELETE /api/v1/coach/calendar
        def destroy
          said = disconnected
          render json: page.merge(said)
        end

        private

        def page = ::Coach::CalendarPage.new(current_user, sign_in: current_sign_in).call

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
