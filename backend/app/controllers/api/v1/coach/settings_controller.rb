module Api
  module V1
    module Coach
      # The coach's settings: cancellation window, minimum notice, travel time, weather step, reschedule
      # limit, distance surcharges, tags and custom times (Coach::Settings).
      class SettingsController < CoachController
        # GET /api/v1/coach/settings
        def show
          render json: settings.call
        end

        # PATCH /api/v1/coach/settings {any of the settings}
        def update
          render json: settings.update!(params)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def settings = ::Coach::Settings.new(coach_profile)
      end
    end
  end
end
