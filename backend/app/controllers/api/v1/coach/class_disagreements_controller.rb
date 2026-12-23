module Api
  module V1
    module Coach
      # The same about one student's place in a group class: each answers the class as it is now.
      # Another coach's class, or a place that isn't in it, is not found.
      class ClassDisagreementsController < DisagreementsController
        private

        def find_lesson
          @now = Time.current
          @lesson = GroupClassPlace.confirmed.find_by(id: params[:place_id], group_class: coach_profile.group_classes.where(id: params[:id]))
          render_error(:not_found, "not_found", Copy.refusal("not_found")) unless @lesson
        end

        def render_lesson = render(json: { group_class: ::GroupClasses::Details.call(GroupClass.find(@lesson.group_class_id), now: @now) })
      end
    end
  end
end
