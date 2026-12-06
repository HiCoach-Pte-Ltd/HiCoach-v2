module Api
  module V1
    # Forgotten password: an emailed code, then a new password. See Identity::PasswordReset.
    class PasswordsController < BaseController
      rescue_from Identity::PasswordReset::InvalidCode do
        render_error :unprocessable_content, "invalid_code", "That code didn't work. Ask for a new one."
      end
      rescue_from Identity::PasswordReset::InvalidPassword do
        render_error :unprocessable_content, "invalid_password", "Use a password of 6 to 128 characters."
      end

      # The same answer whatever the email, so it never says whether an account exists.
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
