module Api
  module V1
    # The last step of connecting Google Calendar in the app, for any signed-in login, coach or student.
    class GoogleCalendarsController < BaseController
      before_action :authenticate_user!

      # POST /api/v1/calendar/google/finish {finish_code} -> {result}: Google's answer, which came back to the
      # app through the browser (GoogleCalendar.finish). It connects only the person who asked to.
      def finish
        render json: { result: GoogleCalendar.finish(current_user, params[:finish_code], now: Time.current) }
      end
    end
  end
end
