module Api
  module V1
    # A parent takes over the login of one of the old app's students under 18 (`parent_question` in the user object;
    # Identity::ParentTakesOver): a code to the parent's own email, then the answer with it.
    class ParentTakeoversController < BaseController
      include EmailCodeLimits

      self.before_parent = %w[create finish]
      before_action :authenticate_user!
      limit_parent_codes

      rescue_from(::Requests::Refused) { |e| render_error :unprocessable_entity, e.code, e.message }

      # POST /api/v1/me/parent/code {email}. What the screen that takes the code tells the parent.
      def create
        email = ::Identity::ParentTakesOver.ask(current_user, text(:email))
        render json: { sent_to: email, code_digits: EmailCodes::DIGITS, code_lasts_minutes: EmailCodes::LASTS.in_minutes.to_i }, status: :accepted
      end

      # POST /api/v1/me/parent {email, code, name, adult, password}. With a notice, every sign-in has ended, this one too.
      def finish
        notice = ::Identity::ParentTakesOver.call(current_user, email: text(:email), code: text(:code), name: params[:name],
                                                  adult: params[:adult] == true, password: text_param(:password), place: "app")
        render json: { user: user_json(current_user), notice: notice }
      end

      private

      def too_many_tries(message) = render_error(:too_many_requests, "too_many_tries", message)
    end
  end
end
