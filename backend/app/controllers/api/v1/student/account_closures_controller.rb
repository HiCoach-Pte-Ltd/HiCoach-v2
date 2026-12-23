module Api
  module V1
    module Student
      # A student or parent closes their own account (Identity::CloseAccount; spec, "A student or parent
      # who leaves"). The same screen and the same closing as the coach's: a login is closed once.
      class AccountClosuresController < StudentController
        # GET /api/v1/student/account_closure: what closing does, what is kept, and what is outstanding
        # or the word to type.
        def show
          render json: closure.call(sign_in: current_sign_in)
        end

        # POST /api/v1/student/account_closure {confirm}: closes the account. Every sign-in has ended by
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
