module Api
  module V1
    # The app calls this on launch to restore a saved session.
    class MeController < BaseController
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

        current_user.update!(whatsapp_number: number)
        render json: { user: user_json(current_user) }
      end

      private

      def update_name
        name = User.given_name(params[:name])
        return render_error(:unprocessable_entity, "invalid_name", User::NAME_ASK) unless name

        current_user.update!(name: name, name_needed: false)
        render json: { user: user_json(current_user) }
      end
    end
  end
end
