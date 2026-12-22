module Api
  module V1
    class SessionsController < BaseController
      before_action :authenticate_user!, only: :destroy

      rescue_from Identity::InvalidToken do
        render_error :unauthorized, "invalid_token", "That sign-in could not be verified."
      end
      rescue_from Identity::ProviderUnavailable do
        render_error :service_unavailable, "provider_unavailable", "Sign-in with that provider is unavailable right now. Try again shortly."
      end
      rescue_from Identity::SocialLogin::PasswordNeeded do |e|
        render json: { error: { code: "password_needed",
                                message: "This email already has a HiCoach account. Enter its password once to sign in with Google from now on.",
                                email: e.email } }, status: :conflict
      end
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
        claims = Identity::GoogleToken.verify(params.require(:id_token))
        render_signed_in Identity::SocialLogin.google(claims, password: params[:password]), way: "google"
      end

      def apple
        claims = Identity::AppleToken.verify(params.require(:identity_token))
        render_signed_in Identity::SocialLogin.apple(claims, name: params[:name]), way: "apple"
      end

      # Deletes this token's allowlist row, so it stops working. Done here rather than by
      # devise-jwt's path-matching middleware so no URL form can return 204 without revoking.
      def destroy
        token = Warden::JWTAuth::HeaderParser.from_env(request.env)
        User.revoke_jwt(Warden::JWTAuth::TokenDecoder.new.call(token), current_user)
        head :no_content
      end

      private

      def render_invalid_login
        render_error :unauthorized, "invalid_login", "Email or password is not right."
      end
    end
  end
end
