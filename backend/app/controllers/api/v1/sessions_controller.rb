module Api
  module V1
    class SessionsController < BaseController
      include PasswordTryLimits

      self.before_parent = %w[destroy destroy_all]
      before_action :authenticate_user!, only: %i[destroy destroy_all]
      # Google's sign-in tries a password only when one is sent, to link an account.
      limit_password_tries only: %i[create google], unless: -> { action_name == "google" && params[:password].blank? }

      rescue_from Identity::InvalidToken do
        render_error :unauthorized, "invalid_token", "That sign-in could not be verified."
      end
      rescue_from Identity::ProviderUnavailable do
        render_error :service_unavailable, "provider_unavailable", Copy.provider_unavailable(action_name)
      end
      rescue_from Identity::SocialLogin::PasswordNeeded do |e|
        render json: { error: { code: "password_needed",
                                message: "This email already has a HiCoach account. Enter its password once to sign in with Google from now on.",
                                email: e.email } }, status: :conflict
      end
      # Someone new: the app shows the tick and sends the same sign-in again with `adult`.
      rescue_from(Identity::SocialLogin::AdultNeeded) { |e| render_error :conflict, "adult_needed", e.message }
      rescue_from(Identity::SocialLogin::SignInAnotherWay) { |e| render_error :conflict, "sign_in_another_way", e.message }
      # A moved account under another email: the app asks for a code with `confirmation`
      # (SignInCodesController), and nobody is signed in until the code is typed.
      rescue_from Identity::SignInCode::Needed do |e|
        render json: { error: { code: "email_code_needed",
                                message: "That account is linked to a HiCoach account under another email. Confirm with a code sent to that email.",
                                confirmation: e.confirmation } }, status: :conflict
      end
      rescue_from(Identity::SocialLogin::WrongPassword) { render_invalid_login }

      def create
        user = Identity::PasswordLogin.call(email: params[:email], password: params[:password])
        return render_invalid_login unless user

        render_signed_in(user, way: "password")
      end

      def google
        render_signed_in Identity::SocialLogin.google(google_claims, password: params[:password], adult: adult?), way: "google"
      end

      def apple
        claims = Identity::AppleToken.verify(params.require(:identity_token))
        user = Identity::SocialLogin.apple(claims, name: params[:name], adult: adult?)
        Identity::AppleLinks.keep_soon(user, claims, code: params[:authorization_code], redirect_uri: params[:redirect_uri])
        render_signed_in user, way: "apple"
      end

      # Deletes this token's allowlist row, so it stops working. Done here rather than by
      # devise-jwt's path-matching middleware so no URL form can return 204 without revoking.
      def destroy
        token = Warden::JWTAuth::HeaderParser.from_env(request.env)
        User.revoke_jwt(Warden::JWTAuth::TokenDecoder.new.call(token), current_user)
        ::Chat::Live.signed_out(current_user)
        head :no_content
      end

      # DELETE /api/v1/sessions: "Sign out on all phones".
      def destroy_all
        render json: { notice: Identity::SignOutEverywhere.call(current_user, now: Time.current) }
      end

      private

      # An app that can ask sends `adult` with every try, false until it is ticked. The test build 2.0.0 (28) can't
      # and never sends it, so nobody is asked there (docs/deploy/releases.md, "The first store release").
      # shortcut: no `adult` counts as ticked, take that away with the first store release.
      def adult? = !params.key?(:adult) || params[:adult] == true

      def google_claims = @google_claims ||= Identity::GoogleToken.verify(params.require(:id_token))

      def password_email = action_name == "google" ? google_claims[:email] : super

      def too_many_tries(message) = render_error(:too_many_requests, "too_many_tries", message)

      def render_invalid_login
        render_error :unauthorized, "invalid_login", "Email or password is not right."
      end
    end
  end
end
