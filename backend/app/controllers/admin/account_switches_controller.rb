module Admin
  # Switching a whole account off and on again, from the person's page (Admin::AccountSwitches).
  class AccountSwitchesController < BaseController
    # Said when the account is off but something it had booked is still open (SwitchedOff keeps
    # trying; the Account card says what is left).
    LEFT = "Some of its bookings couldn't be cancelled just now. HiCoach keeps trying; look again in a few minutes.".freeze

    # POST /admin/accounts/:account_id/switch {reason}
    def create
      act do
        AccountSwitches.off(user, reason: params[:reason], by: current_staff, now: Time.current)
        off = "#{user.name}'s account is switched off."
        SwitchedOff::Booked.new(user, now: Time.current).left_line ? { alert: "#{off} #{LEFT}" } : { notice: off }
      end
    end

    # DELETE /admin/accounts/:account_id/switch
    def destroy
      act { AccountSwitches.on(user, by: current_staff, now: Time.current) && { notice: "#{user.name}'s account is switched on again." } }
    end

    private

    # Only someone who has a page in the panel: a coach, or a student (Admin::Students).
    def user = @user ||= coach&.user || Students.all.find(params[:account_id])

    def coach = @coach ||= CoachProfile.includes(:user).find_by(user_id: params[:account_id])

    def page = coach ? admin_coach_path(coach, anchor: "account") : admin_student_path(user, anchor: "account")

    # The block's flash, or what was refused.
    def act
      redirect_to page, **yield
    rescue Refused => e
      redirect_to page, alert: e.message
    end
  end
end
