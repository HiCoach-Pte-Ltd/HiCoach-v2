module Api
  module V1
    module Coach
      # Base for the coach endpoints: coach role required, and a coach login with no profile yet gets 404.
      class CoachController < BaseController
        before_action :authenticate_user!
        before_action -> { require_role!("coach") }
        before_action :require_coach_profile!

        private

        attr_reader :coach_profile

        def require_coach_profile!
          @coach_profile = current_user.coach_profile
          render_error(:not_found, "not_found", "Finish setting up your coach profile first.") unless @coach_profile
        end
      end
    end
  end
end
