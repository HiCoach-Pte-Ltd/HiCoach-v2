module Api
  module V1
    module Coach
      class LessonsController < CoachController
        def index
          render json: ::Coach::LessonList.new(coach_profile, list: params.fetch(:list, "upcoming").to_s, page: params[:page]).call
        rescue ::Coach::LessonList::InvalidList
          render_error :unprocessable_entity, "invalid_list", "list must be upcoming, completed or cancelled."
        end

        # One of the coach's lessons, as the lesson details screen shows it. Another coach's lesson,
        # or an id that is no lesson, is not found.
        def show
          lesson = Lesson.find_by(id: params[:id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          render json: ::Coach::LessonDetails.new(coach_profile, lesson).call
        end
      end
    end
  end
end
