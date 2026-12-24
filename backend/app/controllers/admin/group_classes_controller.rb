module Admin
  # One group class in the admin panel: who is in it, with the money for each place (Admin::ClassPeople), its
  # history (Admin::LessonTimeline), and its students' reports of the weather and that the coach didn't show up, with what
  # is disagreed about them. Read only, but for staff's answer whether a class was held, given from the Unpaid page
  # (GroupClasses::WasHeld).
  class GroupClassesController < BaseController
    # GET /group_classes/:id
    def show
      @group_class = GroupClass.includes(coach_profile: :user).find(params[:id])
      @people = ClassPeople.new(@group_class, now: Time.current)
      @rows = LessonTimeline.new(@group_class).rows
      reported = NoShowReport.where(group_class_place: @group_class.places).includes(:reported_by, group_class_place: [ :learner, { disagreement: :files } ])
      weather = StudentWeatherReport.where(group_class_place: @group_class.places).includes(:reported_by, group_class_place: :learner)
      @reports = (reported.flat_map { LessonReports.place_no_show(_1, by: by(_1), whose: whose(_1)) } +
                  weather.map { LessonReports.student_weather(_1, what: "Weather, reported by #{by(_1)}") }).sort_by(&:at)
    end

    # POST /group_classes/:id/was_held {held: yes | no}
    def was_held
      raise ActionController::BadRequest, "held #{params[:held]}" unless %w[yes no].include?(params[:held])

      held = params[:held] == "yes"
      group_class = GroupClasses::WasHeld.answer(GroupClass.find(params[:id]), held: held, by: current_staff, now: Time.current)
      redirect_to admin_unpaid_lessons_path, notice: "#{group_class.shown_title} is marked as #{held ? 'held. Its students are charged within 5 minutes.' : 'not held. Nobody is charged, and they and the coach are told.'}"
    rescue Refused => e
      redirect_to admin_unpaid_lessons_path, alert: e.message
    end

    private

    def by(report) = "#{report.reported_by.name} for #{whose(report)}"
    def whose(report) = "#{report.learner.name}'s place"
  end
end
