module Admin
  # Moving one coach's listing from one sport to another, for example "Paddle" to "Padel"
  # (Admin::Sports#move!).
  class CoachSportsController < BaseController
    # PATCH /coaches/:coach_id/sports/:id {to_sport_id}: :id is the sport the listing is on now.
    def update
      coach = CoachProfile.includes(:user).find(params[:coach_id])
      from = Sport.find(params[:id])
      to = Sport.find_by(id: params[:to_sport_id].to_s)
      begin
        raise Refused, "Pick the sport to move to." unless to

        Sports.new.move!(coach, from, to)
        keep_action("Moved the #{from.name} listing to #{to.name}", coach: coach)
        redirect_to admin_coach_path(coach, anchor: "sports"), notice: "#{coach.user.name}'s #{from.name} listing is now #{to.name}."
      rescue Sports::TeachBoth => e
        redirect_to compare_admin_sport_path(from, with: to.id, anchor: "coach-#{coach.id}"), alert: e.message
      rescue Refused => e
        redirect_to admin_coach_path(coach, anchor: "sports"), alert: e.message
      end
    end
  end
end
