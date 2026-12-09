module Api
  module V1
    module Coach
      # The bank account a coach's payouts go to. The account number is passed on to Airwallex and
      # is never kept or logged (config/initializers/filter_parameter_logging.rb).
      class BankAccountsController < CoachController
        # GET /api/v1/coach/bank_account
        def show
          render json: ::Coach::BankAccountPage.new(coach_profile).call
        end

        # PUT /api/v1/coach/bank_account: adds the coach's bank account, or replaces it.
        def update
          ::Coach::SaveBankAccount.new(coach_profile, bank: params[:bank], account_number: params[:account_number],
                                                      account_name: params[:account_name], now: Time.current).call
          render json: ::Coach::BankAccountPage.new(coach_profile).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        rescue Payments::Unavailable => e
          Rails.logger.warn("Bank account not saved: #{e.message}")
          render_error :service_unavailable, "bank_account_unavailable", Copy.refusal("bank_account_unavailable")
        end
      end
    end
  end
end
