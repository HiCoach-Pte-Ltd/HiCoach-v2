module Api
  module V1
    # The phone this sign-in uses, for push notices (PushDevices). The token goes in the body, never
    # in the address: an address is written to the server's logs, and a push token never is.
    class DevicesController < BaseController
      before_action :authenticate_user!

      # POST /api/v1/devices {token, platform, allows_notifications, allows_alarm, app_version}
      def create
        sign_in = current_sign_in
        return render_error(:unauthorized, "unauthorized", "Sign in to continue.") unless sign_in

        device = PushDevices.record(sign_in, token: params[:token], platform: params[:platform],
                                             allows_notifications: params[:allows_notifications],
                                             allows_alarm: params[:allows_alarm], app_version: params[:app_version])
        render json: { device: device_json(device) }
      rescue ::Requests::Refused => e
        render_error e.http_status, e.code, e.message
      rescue ActiveRecord::RecordInvalid, ActiveRecord::InvalidForeignKey
        # The sign-in ended (signed out, password changed) while this request was on its way: the
        # input is checked above, so the sign-in it belongs to is all that can be missing.
        render_error(:unauthorized, "unauthorized", "Sign in to continue.")
      end

      # DELETE /api/v1/devices {token}
      def destroy
        token = params.require(:token)
        return render_error(:bad_request, "bad_request", "A required parameter is missing.") unless token.is_a?(String)
        return render_error(:not_found, "not_found", "That phone isn't signed in to this account.") unless PushDevices.remove(current_user, token)

        head :no_content
      end

      private

      # This request's own sign-in: the allowlisted_jwts row of the bearer token, which
      # authenticate_user! has already checked.
      def current_sign_in
        payload = Warden::JWTAuth::TokenDecoder.new.call(Warden::JWTAuth::HeaderParser.from_env(request.env))
        current_user.allowlisted_jwts.find_by(payload.slice("jti", "aud"))
      end

      def device_json(device)
        device.slice(:platform, :allows_notifications, :allows_alarm, :app_version, :last_seen_at)
      end
    end
  end
end
