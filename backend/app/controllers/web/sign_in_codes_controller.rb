module Web
  # A Google or Apple sign-in on the student pages that needs a code from the account's email first
  # (Identity::SignInCode). The sign-in waits in the session cookie; the page that signed in posts to
  # /auth/code, which emails the code, and hicoach.app/auth/confirm takes it and signs the person in.
  # The waiting sign-in is dropped from the cookie as soon as it is no use: once signed in (any way),
  # when it has ended, when another sign-in starts (SessionsController) and when the person goes Back.
  class SignInCodesController < BaseController
    skip_before_action :ask_parent_first
    include EmailCodeLimits

    helper_method :return_path

    before_action :find_sign_in, except: :destroy
    limit_email_codes "sign_in_code"

    # POST /auth/code {return_to, again}: again from "Send a new code", so the page says so.
    def create
      ::Identity::SignInCode.ask(@sign_in)
      flash[:code_again] = true if params[:again]
      redirect_to sign_in_code_page_path(return_to: return_path), status: :see_other
    end

    # GET /auth/confirm
    def edit; end

    # POST /auth/confirm {code, return_to}
    def finish
      sign_in ::Identity::SignInCode.finish(@sign_in, code: text(:code)), way: @sign_in.provider
      redirect_to return_path, status: :see_other
    rescue ::Identity::SignInCode::Refused => e
      e.code == "sign_in_again" ? start_again(e.message) : refuse(e.message)
    end

    # DELETE /auth/confirm {return_to}: "Back". On a shared computer the next person finds nothing waiting.
    def destroy
      session.delete(:sign_in_confirmation)
      redirect_to return_path, status: :see_other
    end

    private

    def return_path = return_path_or_home

    # With no sign-in waiting, or one that has ended: back to where they came from, to sign in again.
    def find_sign_in
      @sign_in = ::Identity::SignInCode.open(session[:sign_in_confirmation])
      start_again(::Identity::SignInCode::START_AGAIN) unless @sign_in
    end

    def start_again(message)
      flash[:sign_in_error] = message if session.delete(:sign_in_confirmation)
      redirect_to return_path, status: :see_other
    end

    def code_email = @sign_in.user.email

    def too_many_tries(message) = refuse(message)

    # Back to the page for the code, with the reason.
    def refuse(message)
      flash[:code_error] = message
      redirect_to sign_in_code_page_path(return_to: return_path), status: :see_other
    end
  end
end
