module Api
  module V1
    # The app calls this on launch to restore a saved session.
    class MeController < BaseController
      before_action :authenticate_user!

      def show
        render json: { user: user_json(current_user) }
      end

      # PATCH /api/v1/me {whatsapp_number}: the number asked for at sign-up, and changed in Settings.
      def update
        number = WhatsappNumber.normalize(params[:whatsapp_number])
        return render_error(:unprocessable_entity, "invalid_number", WhatsappNumber::ASK) unless number

        current_user.update!(whatsapp_number: number)
        render json: { user: user_json(current_user) }
      end
    end
  end
end
