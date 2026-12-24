module Web
  # "Sign out on all phones", hicoach.app/account/sign_out_everywhere (P37): what it does, and the button. The app
  # asks the same in a sheet.
  class SignOutsController < BaseController
    skip_before_action :ask_parent_first
    self.tab = :account
    PATH = "/account/sign_out_everywhere".freeze

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { connection }, with: -> { slow_down }

    # Signed out, Account asks to sign in.
    before_action -> { redirect_to student_account_page_path, status: :see_other }, unless: :current_user

    def show; end

    def create
      notice = ::Identity::SignOutEverywhere.call(current_user, now: Time.current)
      sign_out
      flash[:notice] = notice
      redirect_to student_home_page_path, status: :see_other
    end
  end
end
