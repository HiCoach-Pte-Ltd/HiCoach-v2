module Api
  module V1
    # Base for every API controller: JWT sign-in check and the one error shape,
    # {"error": {"code": "...", "message": "..."}}.
    class BaseController < ActionController::API
      include TextParams

      # What the login of one of the old app's students under 18 may ask for before a parent has taken it over
      # (Identity::ParentTakesOver): who is signed in, the answer, this phone, and signing out. Nothing else.
      class_attribute :before_parent, default: []

      # What somebody whose sign-in has run out reads on the app's sign-in screen: after 30 days without use, or at
      # the end of the token itself. Recommended: Claude's choice, 23 Dec 2026.
      NOT_USED = "You were signed out, because you hadn't opened the app here for 30 days. Sign in again to carry on and " \
                 "to get notifications on your phone.".freeze
      RAN_OUT = "You were signed out, because it has been a long time since you signed in. Sign in again to carry on and " \
                "to get notifications on your phone.".freeze
      # The other phones after a new password: often two parents share one login. Recommended: Claude's choice, 24 Dec 2026.
      NEW_PASSWORD = "Your password was changed, so you were signed out here. Sign in again with the new password.".freeze

      rescue_from ActionController::ParameterMissing do
        render_error :bad_request, "bad_request", "A required parameter is missing."
      end
      # A sign-in to a switched-off account, by any way in, once the person has shown it is theirs.
      rescue_from(::Identity::Access::Refused) { |e| render_error :forbidden, e.code, e.message }

      before_action :refuse_while_closed

      private

      # HiCoach is closed for a short while: nothing new starts (Paused).
      def refuse_while_closed
        return unless Paused.refuses?(controller_path, action_name) { current_user }

        render_error :service_unavailable, Paused::CODE, Paused.line(controller_path, action_name)
      end

      def current_user
        return @current_user if defined?(@current_user)

        # Bearer token only. Warden's own authenticate would return a user found in the browser
        # session cookie first (this app also serves the web app, and API controllers have no CSRF
        # protection), so decode the token directly: signature, expiry and allowlist are all checked.
        user = user_from_bearer_token
        # A token from before the account was switched off opens nothing (authenticate_user! says why).
        # Switching off deletes the account's tokens, so whose it was is read from its signature.
        holder = user || holder_of_ended_token
        # The sentence of a shut account: switched off by staff, or closed by its own person.
        @shut = ::Identity::Access.sentence(holder) if holder.present? && ::Identity::Access.refused?(holder)
        @current_user = @shut ? nil : user
        @current_user&.seen!
        @current_user
      end

      def user_from_bearer_token
        token = Warden::JWTAuth::HeaderParser.from_env(request.env)
        return nil unless token

        Warden::JWTAuth::UserDecoder.new.call(token, :user, Warden::JWTAuth::EnvHelper.aud_header(request.env))
      rescue JWT::ExpiredSignature
        # Said only of a token HiCoach signed: the signature is checked before the date.
        @ran_out = RAN_OUT
        nil
      rescue JWT::DecodeError
        nil
      end

      # Whose token this was, for one HiCoach signed that hasn't run out but is no longer allowed. It
      # signs nobody in: it only lets a switched-off account, or a phone whose sign-in ended by itself, be told why it is out.
      def holder_of_ended_token
        token = Warden::JWTAuth::HeaderParser.from_env(request.env)
        return nil unless token

        payload = Warden::JWTAuth::TokenDecoder.new.call(token)
        holder = User.find_by(id: payload["sub"])
        @ran_out = why_ended(holder, payload) if holder
        holder
      rescue JWT::DecodeError
        nil
      end

      # Why this sign-in ended by itself, when that is known. A new password deletes its row at once, and the nightly
      # sweep deletes one that wasn't used for 30 days. With the row gone, 30 days are only said of somebody who hasn't
      # used HiCoach at all in that time.
      def why_ended(holder, payload)
        return NOT_USED if holder.allowlisted_jwts.exists?(payload.slice("jti", "aud"))
        return NEW_PASSWORD if ended_by_new_password?(holder, Time.zone.at(payload["iat"]))

        NOT_USED if holder.last_seen_at.present? && holder.last_seen_at <= AllowlistedJwt::KEPT_FOR.ago
      end

      # The phone that changed the password stayed signed in, so its sign-in ended later and for another reason: 30 days
      # without use at the earliest, or "Sign out on all phones".
      def ended_by_new_password?(holder, signed_in_at)
        return false if holder.sign_ins_ended_at&.>=(signed_in_at)

        SecurityEvent.exists?(user: holder, kind: "password_changed", created_at: [ signed_in_at, AllowlistedJwt::KEPT_FOR.ago ].max..)
      end

      # 401 for a switched-off account and for a sign-in that ended by itself (30 days without use, its year, or a new
      # password) too, each with its own code: the app leaves a session on any 401, and shows these words on its sign-in screen.
      def authenticate_user!
        return ask_parent_first if current_user
        return render_error(:unauthorized, ::Identity::Access::CODE, @shut) if @shut
        return render_error(:unauthorized, "sign_in_ran_out", @ran_out) if @ran_out

        render_error :unauthorized, "unauthorized", "Sign in to continue."
      end

      def ask_parent_first
        return if !current_user.parent_needed || before_parent.include?(action_name)

        render_error :forbidden, "parent_needed", ::Identity::ParentTakesOver::FIRST
      end

      # This request's own sign-in: the allowlisted_jwts row of the bearer token. Call after
      # authenticate_user!, which has already checked it; nil when it ended meanwhile.
      def current_sign_in
        payload = Warden::JWTAuth::TokenDecoder.new.call(Warden::JWTAuth::HeaderParser.from_env(request.env))
        current_user.allowlisted_jwts.find_by(payload.slice("jti", "aud"))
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
      # way: how, for the security log (SecurityEvent::WAYS).
      def render_signed_in(user, way:)
        token = User.transaction do
          # Read again and held: a new password, or switching off, ends every sign-in there is. One made meanwhile
          # either sees that here or is there to be ended.
          current = User.lock("FOR SHARE").find(user.id)
          ::Identity::Access.check!(current)
          Paused.check_sign_in!(current)
          next if current.authenticatable_salt != user.authenticatable_salt

          SecurityEvent.signed_in(user, way: way, place: "app")
          token, payload = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil)
          user.on_jwt_dispatch(token, payload)
          token
        end
        return render_error(:conflict, "password_just_changed", "Your password has just changed. Sign in again.") unless token

        render json: { token: token, user: user_json(user) }, status: :created
      end

      def user_json(user)
        { id: user.id, name: user.name, roles: user.roles, sides: ::Identity::Sides.of(user), whatsapp_number: user.whatsapp_number,
          name_needed: user.name_needed, has_password: user.password_set?, parent_question: ::Identity::ParentTakesOver.question(user) }
      end
    end
  end
end
