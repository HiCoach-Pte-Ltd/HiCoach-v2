module Api
  module V1
    module Student
      class HomesController < StudentController
        # GET /api/v1/student/home
        def show
          render json: ::Student::App::Home.new(current_user, now: Time.current).call
        end
      end
    end
  end
end
