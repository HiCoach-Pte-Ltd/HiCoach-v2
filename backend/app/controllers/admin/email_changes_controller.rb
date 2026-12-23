module Admin
  # Changing an account's sign-in email, from the person's page (Admin::EmailChanges; question P54,
  # waits for Joshua).
  class EmailChangesController < BaseController
    # POST /admin/accounts/:account_id/email {email, reason}
    def create
      act do
        EmailChanges.change(user, to: text_param(:email), reason: text_param(:reason), by: current_staff, now: Time.current)
        { notice: "#{user.name}'s sign-in email is now #{user.email}. The old address was told." }
      end
    end

    private

    # Only someone who has a page in the panel: a coach, or a student (Admin::Students).
    def user = @user ||= coach&.user || Students.all.find(params[:account_id])

    def coach = @coach ||= CoachProfile.includes(:user).find_by(user_id: params[:account_id])

    def page = coach ? admin_coach_path(coach, anchor: "account") : admin_student_path(user, anchor: "account")

    def act
      redirect_to page, **yield
    rescue Refused => e
      redirect_to page, **refusal(e)
    end
  end
end
