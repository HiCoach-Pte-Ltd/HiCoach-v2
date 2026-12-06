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
      rescue_from Identity::SocialLogin::SignInAnotherWay do
        render_error :conflict, "sign_in_another_way", "This email already has a HiCoach account. Sign in the way you did before."
      end
      rescue_from(Identity::SocialLogin::WrongPassword) { render_invalid_login }

      def create
        user = Identity::PasswordLogin.call(email: params[:email], password: params[:password])
        return render_invalid_login unless user

        render_signed_in(user)
      end

      def google
        claims = Identity::GoogleToken.verify(params.require(:id_token))
        render_signed_in Identity::SocialLogin.google(claims, password: params[:password])
      end

      def apple
        claims = Identity::AppleToken.verify(params.require(:identity_token))
        render_signed_in Identity::SocialLogin.apple(claims, name: params[:name])
      end

      # Deletes this token's allowlist row, so it stops working. Done here rather than by
      # devise-jwt's path-matching middleware so no URL form can return 204 without revoking.
      def destroy
        token = Warden::JWTAuth::HeaderParser.from_env(request.env)
        User.revoke_jwt(Warden::JWTAuth::TokenDecoder.new.call(token), current_user)
        head :no_content
      end

      private

      def render_signed_in(user)
        token, payload = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil)
        user.on_jwt_dispatch(token, payload)
        render json: { token: token, user: user_json(user) }, status: :created
      end

      def render_invalid_login
        render_error :unauthorized, "invalid_login", "Email or password is not right."
      end
    end
  end
end
