module Admin
  # What a coach told staff about a class a student had asked to cancel for the weather (Weather::AskTheCoach), marked on the
  # Disagreements page.
  class ClassWeatherAnswersController < BaseController
    # POST /class_weather_answers {place_id, rained: yes | no}
    def create
      raise ActionController::BadRequest, "rained #{params[:rained]}" unless %w[yes no].include?(params[:rained])

      place = GroupClassPlace.find(params[:place_id])
      rained = params[:rained] == "yes"
      Weather::AskTheCoach.answer(place, rained: rained, by: current_staff, now: Time.current)
      what = rained ? "stopped by the weather. Nobody is charged, and its students are told" : "played. Its students are charged within 5 minutes"
      redirect_to admin_disagreements_path, notice: "#{place.group_class.shown_title} is marked as #{what}."
    rescue Refused => e
      redirect_to admin_disagreements_path, alert: e.message
    end
  end
end
