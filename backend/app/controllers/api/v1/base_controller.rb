module Api
  module V1
    # Base for every API controller: JWT sign-in check and the one error shape,
    # {"error": {"code": "...", "message": "..."}}.
    class BaseController < ActionController::API
      rescue_from ActionController::ParameterMissing do
        render_error :bad_request, "bad_request", "A required parameter is missing."
      end
      # A sign-in to a switched-off account, by any way in, once the person has shown it is theirs.
      rescue_from(::Identity::Access::Refused) { |e| render_error :forbidden, e.code, e.message }

      private

      def current_user
        return @current_user if defined?(@current_user)

        # Bearer token only. Warden's own authenticate would return a user found in the browser
        # session cookie first (this app also serves the web app, and API controllers have no CSRF
        # protection), so decode the token directly: signature, expiry and allowlist are all checked.
        user = user_from_bearer_token
        # A token from before the account was switched off opens nothing (authenticate_user! says why).
        @switched_off = user.present? && ::Identity::Access.refused?(user)
        @current_user = @switched_off ? nil : user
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

      # 401 for a switched-off account too, with its own code: the app leaves a session on any 401,
      # and shows these words on its sign-in screen.
      def authenticate_user!
        return if current_user
        return render_error(:unauthorized, ::Identity::Access::CODE, ::Identity::Access::SWITCHED_OFF) if @switched_off

        render_error :unauthorized, "unauthorized", "Sign in to continue."
      end

      # Call after authenticate_user!. Renders 403 (and halts the action) unless the user has the role.
      def require_role!(role)
        return if current_user&.has_role?(role)

        render_error :forbidden, "forbidden", "You do not have access to this."
      end

      def render_error(status, code, message)
        render json: { error: { code: code, message: message } }, status: status
      end

      # The answer to every sign-in: a new token and the user. No token is ever made for an account
      # that can't be used, whichever way in led here.
      def render_signed_in(user)
        ::Identity::Access.check!(user)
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
