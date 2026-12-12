module Api
  module V1
    module Student
      # The app's Account tab (piece A9). Changing the WhatsApp number is PATCH /api/v1/me.
      class AccountsController < StudentController
        # GET /api/v1/student/account
        def show
          render json: ::Student::App::AccountScreen.new(current_user, now: Time.current).call
        end
      end
    end
  end
end
