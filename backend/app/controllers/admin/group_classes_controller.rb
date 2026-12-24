module Admin
  # One group class in the admin panel: who is in it, with the money for each place (Admin::ClassPeople), its
  # history (Admin::LessonTimeline), its students' reports that the coach didn't show up, and what is disagreed about
  # their places. Read only.
  class GroupClassesController < BaseController
    # GET /group_classes/:id
    def show
      @group_class = GroupClass.includes(coach_profile: :user).find(params[:id])
      @people = ClassPeople.new(@group_class, now: Time.current)
      @rows = LessonTimeline.new(@group_class).rows
      reported = @group_class.places.left_joins(:no_show_report, :disagreement).where("no_show_reports.id IS NOT NULL OR disagreements.id IS NOT NULL")
                             .preload(:learner, no_show_report: :reported_by, disagreement: :files)
      @reports = reported.flat_map do |place|
        whose = "#{place.learner.name}'s place"
        LessonReports.place(place, reported_by: "#{place.no_show_report&.reported_by&.name} for #{whose}", by: whose)
      end.sort_by(&:at)
    end
  end
end
