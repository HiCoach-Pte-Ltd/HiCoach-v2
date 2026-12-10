module Api
  module V1
    module Coach
      # GET /api/v1/coach/travel?period=2026-12 (as for earnings): what an hour earns with travel, and
      # the distance to each student's lessons. Apart from the rest of "Earnings" because Google is
      # asked each time.
      class TravelController < CoachController
        REQUESTS_A_MINUTE = 20

        include ActionController::RateLimiting

        rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { current_user.id }, with: -> { slow_down }, store: Rails.cache

        rescue_from ::Trips::Unavailable do |e|
          Rails.error.report(e, handled: true)
          render_error(:service_unavailable, "travel_unavailable", Copy.refusal("travel_unavailable"))
        end

        def show
          render json: ::Coach::Travel.new(coach_profile, period: params[:period].to_s).call
        end

        private

        def slow_down
          render_error(:too_many_requests, "slow_down", Copy.refusal("travel_slow_down"))
        end
      end
    end
  end
end
