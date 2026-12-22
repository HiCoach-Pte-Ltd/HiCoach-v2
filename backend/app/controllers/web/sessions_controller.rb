module Web
  # Signing in on the student pages (spec, "Sign-in"): new students sign up with Google or Apple;
  # an account that already has an email and password can sign in with them. The page sends the
  # Google or Apple token here and reloads; the email form posts and comes back.
  class SessionsController < BaseController
    include PasswordTryLimits

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }, only: %i[create google apple]
    limit_password_tries only: :create
    # A sign-in that was waiting for an emailed code (SignInCodesController) ends when another starts.
    before_action -> { session.delete(:sign_in_confirmation) }, only: %i[create google apple]

    # POST /auth/password {email, password, return_to}
    def create
      user = Identity::PasswordLogin.call(email: params[:email], password: params[:password])
      return not_signed_in("Email or password is not right.") unless user

      sign_in(user, way: "password")
      redirect_to return_path
    end

    # POST /auth/google {credential}: the ID token from Sign in with Google.
    def google
      token = params.require(:credential)
      social_sign_in("google") { Identity::SocialLogin.google(Identity::GoogleToken.verify(token)) }
    end

    # POST /auth/apple {id_token, name}: the token from Sign in with Apple, and the name Apple gives
    # on the first sign-in only.
    def apple
      token = params.require(:id_token)
      social_sign_in("apple") { Identity::SocialLogin.apple(Identity::AppleToken.verify(token), name: params[:name]) }
    end

    # GET /auth/apple: the return address Apple needs registered; the popup answers the page itself.
    def apple_return
      head :no_content
    end

    # DELETE /auth {return_to}
    def destroy
      sign_out
      redirect_to return_path
    end

    private

    def return_path = return_path_or_home

    # A page opened before they signed in, or out, in another tab: that is done already, so the page only needs
    # opening again. Otherwise it says so, a sign-in's in the sign-in box.
    def out_of_date
      return (super if current_user) if action_name == "destroy"

      flash[:sign_in_error] = "This page was out of date. Sign in again." unless current_user
    end

    # Back to the page the form was on, with why. The form shows the email again, so only the password
    # is typed twice.
    def not_signed_in(message)
      flash[:sign_in_error] = message
      flash[:sign_in_email] = params[:email].first(254) if params[:email].is_a?(String)
      redirect_to return_path
    end

    def too_many_tries(message) = not_signed_in(message)

    # Signs in whoever the block finds and tells the page to reload, or says why not. A moved account
    # under another email is not signed in: the sign-in waits in the session cookie and the page goes
    # on to ask for a code (SignInCodesController).
    def social_sign_in(way)
      sign_in(yield, way: way)
      render json: { ok: true }
    rescue Identity::SignInCode::Needed => e
      session[:sign_in_confirmation] = e.confirmation
      render json: { code_needed: true }
    rescue Identity::SocialLogin::PasswordNeeded
      refused "This email already has a HiCoach account. Sign in with its email and password below."
    rescue Identity::SocialLogin::SignInAnotherWay, Identity::Access::Refused => e
      refused e.message
    rescue Identity::InvalidToken, Identity::ProviderUnavailable
      refused "That sign-in didn't work. Try again."
    end

    def refused(message)
      render json: { error: message }, status: :unprocessable_entity
    end
  end
end
