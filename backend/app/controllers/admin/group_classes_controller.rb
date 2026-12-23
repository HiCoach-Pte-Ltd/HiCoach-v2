module Admin
  # One group class in the admin panel: who is in it, with the money for each place (Admin::ClassPeople), its
  # history (Admin::LessonTimeline), and its students' reports of the weather and that the coach didn't show up. Read only.
  class GroupClassesController < BaseController
    # GET /group_classes/:id
    def show
      @group_class = GroupClass.includes(coach_profile: :user).find(params[:id])
      @people = ClassPeople.new(@group_class, now: Time.current)
      @rows = LessonTimeline.new(@group_class).rows
      reported = NoShowReport.where(group_class_place: @group_class.places).includes(:reported_by, group_class_place: :learner)
      weather = StudentWeatherReport.where(group_class_place: @group_class.places).includes(:reported_by, group_class_place: :learner)
      @reports = (reported.map { LessonReports.no_show(_1, by: by(_1)) } +
                  weather.map { LessonReports.student_weather(_1, what: "Weather, reported by #{by(_1)}") }).sort_by(&:at)
    end

    private

    def by(report) = "#{report.reported_by.name} for #{report.learner.name}'s place"
  end
end
