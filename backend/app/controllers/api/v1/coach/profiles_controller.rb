module Api
  module V1
    module Coach
      # Becoming a coach: the coach app calls this for a login that isn't a coach with a profile yet
      # (Identity::BecomeCoach). Any signed-in login can; it is the only coach endpoint that needs no
      # coach profile.
      class ProfilesController < BaseController
        before_action :authenticate_user!

        # POST /api/v1/coach/profile: 201 when the profile is made, 200 when it already existed.
        def create
          profile, created = ::Identity::BecomeCoach.new(current_user).call
          render json: { user: user_json(current_user.reload), setup: ::Coach::SetupProgress.new(profile).call },
                 status: created ? :created : :ok
        end
      end
    end
  end
end
