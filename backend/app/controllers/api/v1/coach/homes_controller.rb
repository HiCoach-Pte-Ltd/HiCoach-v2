module Api
  module V1
    module Coach
      class HomesController < BaseController
        before_action :authenticate_user!
        before_action -> { require_role!("coach") }

        def show
          profile = current_user.coach_profile
          return render_error(:not_found, "not_found", "Finish setting up your coach profile first.") unless profile

          render json: ::Coach::HomeSummary.new(profile).call
        end
      end
    end
  end
end
