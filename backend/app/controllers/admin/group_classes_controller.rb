module Admin
  # One group class in the admin panel: who is in it, with the money for each place (Admin::ClassPeople), its
  # history (Admin::LessonTimeline), its students' reports of the weather and that the coach didn't show up, and what is
  # disagreed about their places. Read only, but for staff's answer whether a class was held, given from the Unpaid page
  # (GroupClasses::WasHeld).
  class GroupClassesController < BaseController
    # GET /group_classes/:id
    def show
      @group_class = GroupClass.includes(coach_profile: :user).find(params[:id])
      @people = ClassPeople.new(@group_class, now: Time.current)
      @rows = LessonTimeline.new(@group_class).rows
      places = @group_class.places.includes(:learner, no_show_report: :reported_by, student_weather_report: :reported_by, disagreement: :files)
      @reports = places.flat_map { reports(_1) }.sort_by(&:at)
      @to_decide = places.filter_map(&:disagreement).reject(&:decided_at)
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

    # What was reported about one place, with whose place it is.
    def reports(place)
      whose = "#{place.learner.name}'s place"
      report, weather = place.no_show_report, place.student_weather_report
      [ (LessonReports.no_show(report, by: "#{report.reported_by.name} for #{whose}") if report),
        LessonReports.student_weather(weather, what: "Weather, reported by #{weather&.reported_by&.name} for #{whose}"),
        *LessonReports.disagreement(place.disagreement, by: whose) ].compact
    end
  end
end
