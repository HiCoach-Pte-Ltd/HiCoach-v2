module Api
  module V1
    # Forgotten password (Identity::PasswordReset): ask for a code by email, then send the code
    # with a new password.
    class PasswordResetsController < BaseController
      include EmailCodeLimits

      limit_email_codes "password_reset"

      rescue_from(Identity::PasswordReset::Refused) { |e| render_error :unprocessable_entity, e.code, e.message }

      # POST /api/v1/password_resets {email}. The same answer for every email: what the screen that
      # takes the code tells the person.
      def create
        Identity::PasswordReset.ask(text(:email))
        render json: { code_digits: EmailCodes::DIGITS, code_lasts_minutes: EmailCodes::LASTS.in_minutes.to_i,
                       password_min_length: Identity::PasswordReset::PASSWORD_MIN }, status: :accepted
      end

      # POST /api/v1/password_resets/finish {email, code, password}. Answers as a sign-in does.
      def finish
        user = Identity::PasswordReset.finish(email: text(:email), code: text(:code), password: text(:password), place: "app")
        render_signed_in user, way: "password_reset"
      end

      private

      def too_many_tries(message) = render_error(:too_many_requests, "too_many_tries", message)
    end
  end
end
