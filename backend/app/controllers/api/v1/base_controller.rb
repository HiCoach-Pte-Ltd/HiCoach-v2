module Api
  module V1
    # Base for every API controller: JWT sign-in check and the one error shape,
    # {"error": {"code": "...", "message": "..."}}.
    class BaseController < ActionController::API
      rescue_from ActionController::ParameterMissing do
        render_error :bad_request, "bad_request", "A required parameter is missing."
      end

      private

      def current_user
        return @current_user if defined?(@current_user)

        # Bearer token only. Warden's own authenticate would return a user found in the browser
        # session cookie first (this app also serves the web app, and API controllers have no CSRF
        # protection), so decode the token directly: signature, expiry and allowlist are all checked.
        @current_user = user_from_bearer_token
        @current_user&.seen!
        @current_user
      end

      def user_from_bearer_token
        token = Warden::JWTAuth::HeaderParser.from_env(request.env)
        return nil unless token

        Warden::JWTAuth::UserDecoder.new.call(token, :user, Warden::JWTAuth::EnvHelper.aud_header(request.env))
      rescue JWT::DecodeError
        nil
      end

      def authenticate_user!
        render_error :unauthorized, "unauthorized", "Sign in to continue." unless current_user
      end

      # Call after authenticate_user!. Renders 403 (and halts the action) unless the user has the role.
      def require_role!(role)
        return if current_user&.has_role?(role)

        render_error :forbidden, "forbidden", "You do not have access to this."
      end

      def render_error(status, code, message)
        render json: { error: { code: code, message: message } }, status: status
      end

      # The answer to every sign-in: a new token and the user.
      def render_signed_in(user)
        token, payload = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil)
        user.on_jwt_dispatch(token, payload)
        render json: { token: token, user: user_json(user) }, status: :created
      end

      def user_json(user)
        { id: user.id, name: user.name, roles: user.roles, sides: ::Identity::Sides.of(user), whatsapp_number: user.whatsapp_number }
      end
    end
  end
end
