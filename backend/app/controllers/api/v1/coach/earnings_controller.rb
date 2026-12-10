module Api
  module V1
    module Coach
      # GET /api/v1/coach/earnings?period=2026-12 (a month, 3m, 12m, a year such as 2026, or all): the
      # Money side of the "Earnings" screen. Anything else is this month.
      class EarningsController < CoachController
        def show
          render json: ::Coach::MoneyPage.new(coach_profile, period: params[:period].to_s).call
        end
      end
    end
  end
end
