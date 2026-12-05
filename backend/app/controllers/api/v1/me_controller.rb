module Api
  module V1
    # The app calls this on launch to restore a saved session.
    class MeController < BaseController
      before_action :authenticate_user!

      def show
        render json: { user: user_json(current_user) }
      end
    end
  end
end
