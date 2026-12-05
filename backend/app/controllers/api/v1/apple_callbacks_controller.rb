module Api
  module V1
    # Android only. Apple's web sign-in form-POSTs its result here (the Services ID's return URL);
    # we hand it to the app's callback activity through an Android intent URL. The identity token is
    # verified later, by POST /api/v1/sessions/apple. This action authenticates nothing and creates
    # no session. No CSRF check: Apple's POST is cross-site, and ActionController::API has none.
    class AppleCallbacksController < ActionController::API
      APPLE_PARAMS = %w[code id_token state user error].freeze
      INTENT_SUFFIX = "#Intent;package=com.app.hiCoach;scheme=signinwithapple;end".freeze

      def create
        pairs = APPLE_PARAMS.filter_map { |key| [ key, params[key].to_s ] if params[key].is_a?(String) }
        response.headers["Cache-Control"] = "no-store"
        redirect_to "intent://callback?#{URI.encode_www_form(pairs)}#{INTENT_SUFFIX}",
                    status: :temporary_redirect, allow_other_host: true
      end
    end
  end
end
