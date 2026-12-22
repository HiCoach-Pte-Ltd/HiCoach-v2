module Admin
  # Giving and taking away a coach's badge, with a note (Admin::Verification).
  class CoachVerificationsController < BaseController
    # POST /coaches/:coach_id/verification {note, id, certificate}: "1" for what staff ticked.
    def create
      act { verification.give!(text_param(:note), id: params[:id] == "1", certificate: params[:certificate] == "1") }
    end

    # DELETE /coaches/:coach_id/verification {note}
    def destroy
      act { verification.take_away!(text_param(:note)) }
    end

    private

    def verification = Verification.new(coach, by: current_staff)
    def coach = @coach ||= CoachProfile.includes(:user).find(params[:coach_id])

    def act
      redirect_to admin_coach_path(coach, anchor: "badge"), notice: yield
    rescue Refused => e
      redirect_to admin_coach_path(coach, anchor: "badge"), alert: e.message
    end
  end
end
