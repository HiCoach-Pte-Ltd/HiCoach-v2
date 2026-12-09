module Api
  module V1
    module Coach
      # Finding a student for a lesson link, and the Students tab.
      class StudentsController < CoachController
        # GET /api/v1/coach/students?query=lisa, or ?payer_id= for one person's students
        def index
          render json: ::Coach::StudentSearch.new(coach_profile, query: params[:query], payer_id: params[:payer_id]).call
        end

        # GET /api/v1/coach/students/overview: the Students tab, one row per student with their figures.
        def overview
          render json: ::Coach::StudentsOverview.new(coach_profile).call
        end
      end
    end
  end
end
