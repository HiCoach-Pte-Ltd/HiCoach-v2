module Admin
  # One group class in the admin panel: who is in it, with the money for each place (Admin::ClassPeople), and its
  # history (Admin::LessonTimeline). Read only.
  class GroupClassesController < BaseController
    # GET /group_classes/:id
    def show
      @group_class = GroupClass.includes(coach_profile: :user).find(params[:id])
      @people = ClassPeople.new(@group_class, now: Time.current)
      @rows = LessonTimeline.new(@group_class).rows
    end
  end
end
