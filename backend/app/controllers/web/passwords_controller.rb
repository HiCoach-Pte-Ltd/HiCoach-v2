module Web
  # "Change password" in Account (Identity::ChangePassword), as in the app. The address answers as Account does for
  # someone signed out, or with no password.
  class PasswordsController < BaseController
    include PasswordTryLimits
    self.tab = :account

    before_action { redirect_to student_account_page_path unless current_user&.password_set? }
    limit_password_tries only: :update

    # GET /account/password
    def edit; end

    # POST /account/password {current_password, password}
    def update
      ::Identity::ChangePassword.call(current_user, current: text_param(:current_password).to_s, password: text_param(:password).to_s, place: "web")
      # Every sign-in from before the change ends (current_user); this one goes on.
      session[:password_stamp] = current_user.authenticatable_salt
      flash[:notice] = "Password changed. Your other phones and browsers have to sign in again."
      redirect_to student_account_page_path, status: :see_other
    rescue ::Identity::PasswordReset::Refused => e
      refuse(e.message, field: e.code == "invalid_password" ? "password" : "current_password")
    end

    private

    def password_email = current_user.email
    def too_many_tries(message) = refuse(message, field: "current_password")

    def refuse(message, field:)
      flash[:password_error] = { "field" => field, "message" => message }
      redirect_to change_password_page_path, status: :see_other
    end
  end
end
