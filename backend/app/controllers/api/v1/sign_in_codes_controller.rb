module Api
  module V1
    # A Google or Apple sign-in that answered `email_code_needed` (Identity::SignInCode): ask for the
    # code by email, then send the code. Both take the `confirmation` that sign-in answered with.
    class SignInCodesController < BaseController
      include EmailCodeLimits

      before_action :find_sign_in
      limit_email_codes "sign_in_code"

      rescue_from(Identity::SignInCode::Refused) { |e| render_error :unprocessable_entity, e.code, e.message }

      # POST /api/v1/sign_in_codes {confirmation}. What the screen that takes the code tells the person.
      def create
        Identity::SignInCode.ask(@sign_in)
        render json: { sent_to: Identity::SignInCode.hint(@sign_in.user.email), code_digits: EmailCodes::DIGITS,
                       code_lasts_minutes: EmailCodes::LASTS.in_minutes.to_i }, status: :accepted
      end

      # POST /api/v1/sign_in_codes/finish {confirmation, code}. Answers as a sign-in does.
      def finish
        render_signed_in Identity::SignInCode.finish(@sign_in, code: text(:code)), way: @sign_in.provider
      end

      private

      def find_sign_in
        @sign_in = Identity::SignInCode.open(text(:confirmation))
        render_error :unprocessable_entity, "sign_in_again", Identity::SignInCode::START_AGAIN unless @sign_in
      end

      def code_email = @sign_in.user.email

      def too_many_tries(message) = render_error(:too_many_requests, "too_many_tries", message)
    end
  end
end
