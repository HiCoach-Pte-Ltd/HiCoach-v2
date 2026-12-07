module Api
  module V1
    module Coach
      # Finding a student for a lesson link.
      class StudentsController < CoachController
        # GET /api/v1/coach/students?query=lisa
        def index
          render json: ::Coach::StudentSearch.new(coach_profile, query: params[:query]).call
        end
      end
    end
  end
end
