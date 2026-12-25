module Admin
  # Staff take a parent off a child, from the parent's page (Admin::ParentRemovals; question P53,
  # waits for Joshua).
  class ParentRemovalsController < BaseController
    # POST /admin/accounts/:account_id/children/:child_id/parent_removal {parent_id, reason}
    def create
      parent = User.find(params[:parent_id])
      act do
        ParentRemovals.remove(child: child, parent: parent, reason: text_param(:reason), by: current_staff, now: Time.current)
        { notice: "#{parent.name} is no longer a parent of #{child.name}. #{parent.name} was told." }
      end
    end

    private

    # The child, among the page account's own children, so staff act within the page they are on.
    def child = @child ||= Children.of(user).find { _1.id == params[:child_id] } || raise(ActiveRecord::RecordNotFound)

    def user = @user ||= coach&.user || Students.all.find(params[:account_id])

    def coach = @coach ||= CoachProfile.includes(:user).find_by(user_id: params[:account_id])

    def page = coach ? admin_coach_path(coach, anchor: "people") : admin_student_path(user, anchor: "people")

    def act
      redirect_to page, **yield
    rescue Refused => e
      redirect_to page, **refusal(e)
    end
  end
end
