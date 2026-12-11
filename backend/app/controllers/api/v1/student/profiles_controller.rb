module Api
  module V1
    module Student
      # A new person answered "I'm a student or parent" (Identity::BecomeStudent).
      class ProfilesController < BaseController
        before_action :authenticate_user!

        # POST /api/v1/student/profile: sending it twice changes nothing.
        def create
          ::Identity::BecomeStudent.call(current_user)
          render json: { user: user_json(current_user) }
        end
      end
    end
  end
end
