module Api
  module V1
    module Coach
      # GET /api/v1/coach/earnings_trend?period=12m (3m, 12m, a year such as 2026, or all): Home's
      # earnings trend graph.
      class EarningsTrendsController < CoachController
        def show
          render json: ::Coach::EarningsTrend.new(coach_profile, period: params[:period]).call
        end
      end
    end
  end
end
