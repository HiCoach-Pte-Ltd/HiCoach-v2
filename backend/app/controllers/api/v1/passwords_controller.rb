module Api
  module V1
    # Forgotten password: an emailed code, then a new password. See Identity::PasswordReset.
    class PasswordsController < BaseController
      # Per email, each action counted on its own. Per-IP limits are for the deploy (see the
      # handover). The store is the app's cache (Solid Cache in production).
      RATE_LIMIT = {
        to: 5, within: 15.minutes,
        by: -> { Identity::PasswordReset.normalize_email(params[:email]) },
        with: -> { render_error :too_many_requests, "too_many_requests", "Too many tries. Try again in 15 minutes." }
      }.freeze
      rate_limit(**RATE_LIMIT, name: "code", only: :code)
      rate_limit(**RATE_LIMIT, name: "reset", only: :reset)

      rescue_from Identity::PasswordReset::InvalidCode do
        render_error :unprocessable_content, "invalid_code", "That code didn't work. Ask for a new one."
      end
      rescue_from Identity::PasswordReset::InvalidPassword do
        render_error :unprocessable_content, "invalid_password", "Use a password of 6 to 128 characters."
      end

      # The same answer and the same work (one queued job) whatever the email.
      def code
        Identity::PasswordReset.send_code(email: params.require(:email))
        render json: {}, status: :accepted
      end

      def reset
        render_signed_in Identity::PasswordReset.reset(
          email: params.require(:email), code: params.require(:code), password: params[:password]
        )
      end
    end
  end
end
