module Api
  module V1
    module Coach
      # GET /api/v1/coach/wallet: the Wallet tab.
      class WalletsController < CoachController
        def show
          render json: ::Coach::Wallet.new(coach_profile).call
        end
      end
    end
  end
end
