module Admin
  # One group class's history in the admin panel (Admin::LessonTimeline). Read only.
  class GroupClassesController < BaseController
    # GET /group_classes/:id
    def show
      @group_class = GroupClass.includes(coach_profile: :user).find(params[:id])
      @rows = LessonTimeline.new(@group_class).rows
    end
  end
end
