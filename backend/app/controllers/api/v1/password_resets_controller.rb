module Api
  module V1
    # Forgotten password (Identity::PasswordReset): ask for a code by email, then send the code
    # with a new password.
    class PasswordResetsController < BaseController
      include PasswordResetLimits

      rescue_from(Identity::PasswordReset::Refused) { |e| render_error :unprocessable_entity, e.code, e.message }

      # POST /api/v1/password_resets {email}. The same answer for every email: what the screen that
      # takes the code tells the person.
      def create
        Identity::PasswordReset.ask(params[:email])
        render json: { code_lasts_minutes: EmailCodes::LASTS.in_minutes.to_i, password_min_length: Devise.password_length.min },
               status: :accepted
      end

      # POST /api/v1/password_resets/finish {email, code, password}. Answers as a sign-in does.
      def finish
        render_signed_in Identity::PasswordReset.finish(email: params[:email], code: params[:code], password: params[:password])
      end

      private

      def too_many_tries(message) = render_error(:too_many_requests, "too_many_tries", message)
    end
  end
end
