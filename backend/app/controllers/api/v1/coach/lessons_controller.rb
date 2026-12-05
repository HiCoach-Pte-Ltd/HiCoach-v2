module Api
  module V1
    module Coach
      class LessonsController < CoachController
        def index
          render json: ::Coach::LessonList.new(coach_profile, list: params.fetch(:list, "upcoming").to_s, page: params[:page]).call
        rescue ::Coach::LessonList::InvalidList
          render_error :unprocessable_entity, "invalid_list", "list must be upcoming, completed or cancelled."
        end
      end
    end
  end
end
