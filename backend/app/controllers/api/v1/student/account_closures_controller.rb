module Api
  module V1
    module Student
      # A student or parent closes their own account (Identity::CloseAccount; spec, "A student or parent
      # who leaves"). The same screen and the same closing as the coach's: a login is closed once.
      class AccountClosuresController < StudentController
        # GET /api/v1/student/account_closure: what closing does, what is kept, and what is outstanding
        # or the word to type. ?ends_credit=1, from an app that shows it: what becomes of unused credit, which then
        # doesn't stop the closing.
        def show
          render json: closure(ends_credit: params[:ends_credit].present?).call(sign_in: current_sign_in)
        end

        # POST /api/v1/student/account_closure {confirm, credit}: closes the account. Every sign-in has ended by
        # the time this answers, this one too: the app goes to its sign-in screen and shows the notice.
        def create
          render json: closure.close!(text_param(:confirm), credit: text_param(:credit))
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def closure(**more) = ::Identity::CloseAccount.new(current_user, now: Time.current, **more)
      end
    end
  end
end
