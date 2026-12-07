module Api
  module V1
    module Coach
      # The set-up path's steps and which are done (Coach::SetupProgress).
      class SetupsController < CoachController
        # GET /api/v1/coach/setup
        def show
          render json: ::Coach::SetupProgress.new(coach_profile).call
        end

        # POST /api/v1/coach/setup/invite_done: the coach shared their booking page from the Invite step.
        def invite_done
          render json: ::Coach::SetupProgress.new(coach_profile).invite_done!
        end
      end
    end
  end
end
