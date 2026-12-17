module Admin
  # Giving and taking away a coach's verified badge, with a note (Admin::Verification).
  class CoachVerificationsController < BaseController
    # POST /coaches/:coach_id/verification {note}
    def create
      act { Verification.new(coach, by: current_staff).give!(text_param(:note)) && "#{coach.user.name} is verified." }
    end

    # DELETE /coaches/:coach_id/verification {note}
    def destroy
      act { Verification.new(coach, by: current_staff).take_away!(text_param(:note)) && "#{coach.user.name} is no longer verified." }
    end

    private

    def coach = @coach ||= CoachProfile.includes(:user).find(params[:coach_id])

    def act
      redirect_to admin_coach_path(coach, anchor: "badge"), notice: yield
    rescue Refused => e
      redirect_to admin_coach_path(coach, anchor: "badge"), alert: e.message
    end
  end
end
