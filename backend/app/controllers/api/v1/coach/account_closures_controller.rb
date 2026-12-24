module Api
  module V1
    module Coach
      # The coach closes their own account (Identity::CloseAccount; spec, "A coach who leaves"). A login
      # that is also a student's or a parent's closes here too, once both sides are clear.
      class AccountClosuresController < CoachController
        # GET /api/v1/coach/account_closure: what closing does, what is kept, and what is outstanding
        # or the word to type.
        def show
          render json: closure.call(sign_in: current_sign_in)
        end

        # POST /api/v1/coach/account_closure {confirm}: closes the account. Every sign-in has ended by
        # the time this answers, this one too: the app goes to its sign-in screen and shows the notice.
        def create
          render json: closure.close!(text_param(:confirm))
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def closure = ::Identity::CloseAccount.new(current_user, now: Time.current)
      end
    end
  end
end
