module Api
  module V1
    module Coach
      class HomesController < CoachController
        def show
          render json: ::Coach::HomeSummary.new(coach_profile).call
        end
      end
    end
  end
end
