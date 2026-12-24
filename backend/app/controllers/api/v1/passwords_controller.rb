module Api
  module V1
    # "Change password" (Identity::ChangePassword). A wrong current password is a 422: a 401 signs the app out.
    class PasswordsController < BaseController
      include PasswordTryLimits

      before_action :authenticate_user!
      limit_password_tries

      rescue_from(Identity::PasswordReset::Refused) { |e| render_error :unprocessable_entity, e.code, e.message }

      # POST /api/v1/me/password {current_password, password}
      def create
        Identity::ChangePassword.call(current_user, current: text_param(:current_password).to_s, password: text_param(:password).to_s, place: "app",
                                                    sign_in: current_sign_in)
        render json: { user: user_json(current_user) }
      end

      private

      def password_email = current_user.email
      def too_many_tries(message) = render_error(:too_many_requests, "too_many_tries", message)
    end
  end
end
