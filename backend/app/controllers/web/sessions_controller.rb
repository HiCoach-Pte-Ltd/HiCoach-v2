module Web
  # Signing in on the student pages (spec, "Sign-in"): new students sign up with Google or Apple;
  # an account that already has an email and password can sign in with them. The page sends the
  # Google or Apple token here and reloads; the email form posts and comes back.
  class SessionsController < BaseController
    skip_before_action :ask_parent_first
    include PasswordTryLimits

    WRONG_LOGIN = "Email or password is not right.".freeze

    # Wider than the pages' limit: nobody is signed in yet, so everyone behind a phone network's one address counts together.
    rate_limit to: 4 * REQUESTS_A_MINUTE, within: 1.minute, by: -> { connection }, with: -> { slow_down }, only: %i[create google apple]
    # Google's sign-in tries a password only when one is sent, to link an account.
    limit_password_tries only: %i[create google], unless: -> { action_name == "google" && params[:password].blank? }
    # A sign-in that was waiting for an emailed code (SignInCodesController) ends when another starts.
    before_action -> { session.delete(:sign_in_confirmation) }, only: %i[create google apple]

    # The sign-in page was left open while its session ended: the browser was closed, or someone signed in or
    # out in another tab. Back to the page, fresh: it says so, or shows them signed in already. Signing out
    # from such a page still gives the 422 page, or it would look done when it wasn't.
    rescue_from ActionController::InvalidAuthenticityToken do |e|
      raise e if action_name == "destroy"

      keep_for_form("This page was open too long. Sign in again.") unless current_user
      request.format.json? ? render(json: { reload: true }) : redirect_to(return_path, status: :see_other)
    end

    # Read before the action too, for the limit on password tries.
    rescue_from Identity::InvalidToken do
      refused "That sign-in didn't work. Try again."
    end
    rescue_from Identity::ProviderUnavailable do
      refused Copy.provider_unavailable(action_name)
    end

    # POST /auth/password {email, password, return_to}
    def create
      user = Identity::PasswordLogin.call(email: params[:email], password: params[:password])
      return not_signed_in(WRONG_LOGIN) unless user

      sign_in(user, way: "password")
      redirect_to return_path
    end

    # POST /auth/google {credential, password, adult}: the ID token from Sign in with Google, and the account's
    # password when the page was told it is needed once (password_for). adult: someone new ticked "I'm 18 or
    # over" when the page asked (adult_needed).
    def google
      social_sign_in("google") { Identity::SocialLogin.google(google_claims, password: params[:password], adult: adult?) }
    end

    # POST /auth/apple {id_token, name, code, adult}: the token from Sign in with Apple, the name Apple gives on the
    # first sign-in only, and Apple's one-time code (Identity::AppleLinks).
    def apple
      token = params.require(:id_token)
      social_sign_in("apple") do
        claims = Identity::AppleToken.verify(token)
        Identity::SocialLogin.apple(claims, name: params[:name], adult: adult?).tap do |user|
          Identity::AppleLinks.keep_soon(user, claims, code: params[:code], redirect_uri: apple_return_url)
        end
      end
    end

    # GET /auth/apple: the return address Apple needs registered; the popup answers the page itself.
    def apple_return
      head :no_content
    end

    # DELETE /auth {return_to}
    def destroy
      user = current_user
      EndedWebSignIn.add(session)
      sign_out
      ::Chat::Live.signed_out(user) if user
      redirect_to return_path
    end

    private

    def return_path = return_path_or_home

    def adult? = params[:adult] == true

    # Back to the page the form was on, with why. The form shows the email again, so only the password
    # is typed twice.
    def not_signed_in(message)
      keep_for_form(message)
      redirect_to return_path
    end

    def keep_for_form(message)
      flash[:sign_in_error] = message
      flash[:sign_in_email] = params[:email].first(254) if params[:email].is_a?(String)
    end

    def google_claims = @google_claims ||= Identity::GoogleToken.verify(params.require(:credential))

    # Whose password it is (PasswordTryLimits): with Google, the email Google gives.
    def password_email = action_name == "google" ? google_claims[:email] : super

    def too_many_tries(message)
      action_name == "google" ? refused(message, status: :too_many_requests) : not_signed_in(message)
    end

    # Signs in whoever the block finds and tells the page to reload, or says why not. A moved account
    # under another email is not signed in: the sign-in waits in the session cookie and the page goes
    # on to ask for a code (SignInCodesController).
    def social_sign_in(way)
      sign_in(yield, way: way)
      # asks: their name or number is asked before the page they came for.
      render json: { ok: true, asks: ask_first ? true : nil }.compact
    rescue Identity::SignInCode::Needed => e
      session[:sign_in_confirmation] = e.confirmation
      render json: { code_needed: true }
    rescue Identity::SocialLogin::AdultNeeded
      render json: { adult_needed: true }
    rescue Identity::SocialLogin::PasswordNeeded => e
      refused "This email already has a HiCoach account. Enter its password once to sign in with Google from now on.", password_for: e.email
    rescue Identity::SocialLogin::WrongPassword
      refused WRONG_LOGIN
    rescue Identity::SocialLogin::SignInAnotherWay, Identity::Access::Refused => e
      refused e.message
    end

    def refused(message, status: :unprocessable_entity, **more)
      render json: { error: message, **more }, status: status
    end
  end
end
