module Api
  module V1
    module Coach
      class WithdrawalsController < CoachController
        # GET /api/v1/coach/withdrawals {page}: the coach's withdrawals, newest first, 20 a page.
        def index
          render json: ::Coach::Wallet.new(coach_profile).withdrawals_page(params[:page])
        end

        # POST /api/v1/coach/withdrawals: withdraws everything available. Answers the wallet as it now is.
        def create
          ::Coach::Withdraw.new(coach_profile, now: Time.current).call
          render json: ::Coach::Wallet.new(coach_profile).call, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
