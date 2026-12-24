module Api
  module V1
    # The app calls this on launch to restore a saved session.
    class MeController < BaseController
      self.before_parent = %w[show parent]
      before_action :authenticate_user!

      def show
        render json: { user: user_json(current_user) }
      end

      # PATCH /api/v1/me {whatsapp_number}: the number asked for at sign-up, and changed in Settings.
      # PATCH /api/v1/me {name}: the name asked of a login moved from v1 without one (name_needed).
      def update
        return update_name if params.key?(:name)

        number = WhatsappNumber.normalize(params[:whatsapp_number])
        return render_error(:unprocessable_entity, "invalid_number", WhatsappNumber::ASK) unless number

        current_user.take_whatsapp_number!(number)
        render json: { user: user_json(current_user) }
      end

      # POST /api/v1/me/parent {name, adult, password}: the answer to `parent_question` (Identity::ParentTakesOver). With
      # a notice, every sign-in has ended, this one too.
      def parent
        notice = ::Identity::ParentTakesOver.call(current_user, name: params[:name], adult: params[:adult] == true, password: text_param(:password), place: "app")
        render json: { user: user_json(current_user), notice: notice }
      rescue ::Requests::Refused => e
        render_error :unprocessable_entity, e.code, e.message
      end

      private

      def update_name
        current_user.take_name!(params[:name])
        render json: { user: user_json(current_user) }
      rescue ::Requests::Refused => e
        render_error :unprocessable_entity, e.code, e.message
      end
    end
  end
end
