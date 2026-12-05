module Api
  module V1
    module Coach
      class RequestsController < CoachController
        def index
          render json: ::Coach::Requests.new(coach_profile).call
        end
      end
    end
  end
end
