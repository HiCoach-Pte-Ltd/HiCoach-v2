module Admin
  # Staff adding a penalty point to a coach, or removing one, with a reason (Admin::PenaltyPoints).
  class PenaltyPointsController < BaseController
    # POST /coaches/:coach_id/penalty_points {note, press}
    def create
      act do
        PenaltyPoints.new(coach, by: current_staff).add!(text_param(:note), press: text_param(:press))
        "Point added. #{coach.user.name} has #{points_line}."
      end
    end

    # DELETE /coaches/:coach_id/penalty_points/:id {note}
    def destroy
      act do
        PenaltyPoints.new(coach, by: current_staff).remove!(coach.penalty_points.find(params[:id]), text_param(:note))
        "Point removed. #{coach.user.name} has #{points_line}."
      end
    end

    private

    def coach = @coach ||= CoachProfile.includes(:user).find(params[:coach_id])

    def points_line
      count = coach.penalty_points.reload && coach.penalty_points_now
      "#{count} #{count == 1 ? 'point' : 'points'} now#{', and is hidden from search' if count >= PenaltyPoint::HIDDEN_AT}"
    end

    def act
      redirect_to admin_coach_path(coach, anchor: "points"), notice: yield
    rescue Refused => e
      redirect_to admin_coach_path(coach, anchor: "points"), alert: e.message
    end
  end
end
