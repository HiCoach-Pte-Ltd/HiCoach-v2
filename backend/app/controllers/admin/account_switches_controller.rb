module Admin
  # Switching a whole account off and on again, from the person's page (Admin::AccountSwitches).
  class AccountSwitchesController < BaseController
    # POST /admin/accounts/:account_id/switch {reason}
    def create
      act { AccountSwitches.off(user, reason: params[:reason], by: current_staff, now: Time.current) && "#{user.name}'s account is switched off." }
    end

    # DELETE /admin/accounts/:account_id/switch
    def destroy
      act { AccountSwitches.on(user, by: current_staff, now: Time.current) && "#{user.name}'s account is switched on again." }
    end

    private

    # Only someone who has a page in the panel: a coach, or a student (Admin::Students).
    def user = @user ||= coach&.user || Students.all.find(params[:account_id])

    def coach = @coach ||= CoachProfile.includes(:user).find_by(user_id: params[:account_id])

    def page = coach ? admin_coach_path(coach, anchor: "account") : admin_student_path(user, anchor: "account")

    BUSY = "A booking on this account was being changed at the same moment, so nothing has changed. Try again.".freeze

    def act
      redirect_to page, notice: yield
    rescue Refused => e
      redirect_to page, alert: e.message
    rescue ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout
      # The database stopped it to let the other change through; everything it did was undone.
      redirect_to page, alert: BUSY
    end
  end
end
