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

        # The answer to accepting or declining a request: the Requests screen as it now stands, its
        # count, and the learners whose requests were declined because the coach took their time.
        # extra: more fields for one kind of answer (a series' skipped_dates and ends_line).
        def render_requests_after_answer(declined_names, **extra)
          render json: ::Coach::Requests.new(coach_profile).call.merge(
            requests_waiting: ::Coach::Requests.waiting_count(coach_profile), declined_names: declined_names, **extra
          )
        end

        def require_coach_profile!
          @coach_profile = current_user.coach_profile
          render_error(:not_found, "not_found", "Finish setting up your coach profile first.") unless @coach_profile
        end
      end
    end
  end
end
