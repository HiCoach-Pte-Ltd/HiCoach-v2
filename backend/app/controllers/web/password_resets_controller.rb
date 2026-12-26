module Web
  # Forgotten password on the student pages (Identity::PasswordReset): hicoach.app/auth/forgot asks
  # for the email, hicoach.app/auth/reset for the emailed code and a new password, which signs the
  # person in. The email waits in the session cookie between the two pages.
  class PasswordResetsController < BaseController
    skip_before_action :ask_parent_first
    include EmailCodeLimits

    limit_email_codes "password_reset"

    helper_method :return_path

    # GET /auth/forgot
    def new; end

    # POST /auth/forgot {email, return_to, again}: again from "Send a new code", so the page says so. The same answer for every email.
    def create
      ::Identity::PasswordReset.ask(text(:email))
      session[:reset_email] = text(:email).strip.first(254)
      flash[:code_again] = true if params[:again]
      redirect_to reset_password_page_path(return_to: return_path), status: :see_other
    end

    # GET /auth/reset
    def edit
      redirect_to forgot_password_page_path(return_to: return_path) if session[:reset_email].blank?
    end

    # POST /auth/reset {code, password, return_to}
    def finish
      user = ::Identity::PasswordReset.finish(email: session[:reset_email].to_s, code: text(:code), password: text(:password), place: "web")
      sign_in user, way: "password_reset"
      redirect_to return_path, status: :see_other
    rescue ::Identity::PasswordReset::Refused => e
      return refuse(e.message) unless e.code == "invalid_password"

      # Only the password was refused, before the code was looked at: said beside its box, and the code stays.
      flash[:reset_password_error] = e.message
      flash[:reset_code] = text(:code).first(20)
      redirect_to reset_password_page_path(return_to: return_path), status: :see_other
    end

    private

    def return_path = return_path_or_home

    def too_many_tries(message) = refuse(message)

    # Back to the page the form was on, with the reason. "Send a new code" is on the page that takes the code: past the
    # day's limit the newest code can still be typed there.
    def refuse(message)
      flash[:reset_error] = message
      asked = action_name == "create" && !params[:again]
      # The form shows the email again (only the first page has one to show).
      flash[:reset_typed] = text(:email).first(254) if asked
      page = asked ? forgot_password_page_path(return_to: return_path) : reset_password_page_path(return_to: return_path)
      redirect_to page, status: :see_other
    end
  end
end
