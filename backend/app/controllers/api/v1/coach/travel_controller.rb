module Api
  module V1
    module Coach
      # Travel in "Earnings", for a period as in earnings.
      #   GET  /api/v1/coach/travel?period=2026-12   whether the coach can ask now; asks Google nothing
      #   POST /api/v1/coach/travel {"period"}       the figures, once a month for each coach
      class TravelController < CoachController
        rescue_from(::Coach::TravelOnce::Used) { refuse(:conflict, "travel_used") }
        rescue_from(::Trips::NoneLeft) { refuse(:conflict, "travel_none_left") }
        rescue_from(::Trips::ShareUsed) { refuse(:conflict, "travel_share_used") }
        rescue_from ::Trips::Unavailable do |e|
          Rails.error.report(e, handled: true)
          refuse(:service_unavailable, "travel_unavailable")
        end

        def show = render(json: travel.call)
        def create = render(json: travel.look!)

        private

        def travel = ::Coach::TravelOnce.new(coach_profile, period: params[:period].to_s)
        def refuse(status, code) = render_error(status, code, Copy.refusal(code))
      end
    end
  end
end
