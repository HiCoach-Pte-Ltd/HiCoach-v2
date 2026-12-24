module Web
  # hicoach.app/account/earlier: the code from the first account's email, typed signed in to the second
  # (Identity::OldAccountCode). Staff start it and finish it; this page moves nothing.
  class OldAccountsController < BaseController
    include EmailCodeLimits
    self.tab = :account

    before_action :find_join
    limit_email_codes "old_account"

    # GET /account/earlier
    def edit; end

    # POST /account/earlier/code: "Send a new code".
    def create
      ::Identity::OldAccountCode.ask(@join)
      flash[:code_again] = true
      redirect_to old_account_page_path, status: :see_other
    end

    # POST /account/earlier {code}
    def finish
      return refuse(EmailCodes::WRONG) unless ::Identity::OldAccountCode.finish(@join, text(:code))

      flash[:notice] = "That's the right code. HiCoach checks both accounts and emails you at #{current_user.email} when it's done. You are signed out then: sign in again the way you did now."
      redirect_to student_account_page_path, status: :see_other
    end

    private

    def find_join
      return go_sign_in unless current_user

      @join = AccountJoin.waiting_for(current_user) or redirect_to(student_account_page_path)
    end

    def code_email = @join.first.email
    def too_many_tries(message) = refuse(message)

    def refuse(message)
      flash[:code_error] = message
      redirect_to old_account_page_path, status: :see_other
    end
  end
end
