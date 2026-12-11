module Api
  module V1
    module Coach
      # GET /api/v1/coach/students_away?period=2026-12 (this month or one of the 12 after it): the holiday
      # outlook. Anything else is this month.
      class StudentsAwayController < CoachController
        def show
          render json: ::Coach::StudentsAway.new(coach_profile, period: params[:period].to_s).call
        end
      end
    end
  end
end
