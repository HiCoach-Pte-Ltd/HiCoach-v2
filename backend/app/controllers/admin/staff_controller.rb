module Admin
  # The staff list: who can sign in to the admin panel (spec, "Admin panel sign-in", 8 Dec 2026).
  class StaffController < BaseController
    ACTIONS_SHOWN = 50

    # GET /admin/staff
    def index
      @staff = StaffMember.active.includes(:user, :added_by).order(:email)
      @approver = StaffMember.approves_payouts?(current_staff)
      @removed = StaffMember.where.not(removed_at: nil).includes(:removed_by).order(removed_at: :desc).limit(50)
      @actions = StaffAction.includes(:staff, coach_profile: :user).order(created_at: :desc, id: :desc).limit(ACTIONS_SHOWN)
    end

    # POST /admin/staff {email}
    def create
      staff = StaffList.new(by: current_staff).add!(params[:email])
      redirect_to admin_staff_index_path, notice: "#{staff.email} can now sign in."
    rescue StaffList::Refused => e
      redirect_to admin_staff_index_path, alert: e.message
    end

    # DELETE /admin/staff/:id
    def destroy
      staff = StaffMember.active.find(params[:id])
      StaffList.new(by: current_staff).remove!(staff)
      redirect_to admin_staff_index_path, notice: "#{staff.email} can no longer sign in."
    rescue StaffList::Refused => e
      redirect_to admin_staff_index_path, alert: e.message
    end

    # POST /admin/staff/:id/approver: names them to approve payouts. Only for someone who already does.
    def approver
      staff = StaffList.new(by: current_staff).approves_payouts!(StaffMember.active.find(params[:id]), true)
      redirect_to admin_staff_index_path, notice: "#{staff.email} can now approve payouts."
    rescue StaffList::Refused => e
      redirect_to admin_staff_index_path, alert: e.message
    end

    # DELETE /admin/staff/:id/approver
    def not_approver
      staff = StaffList.new(by: current_staff).approves_payouts!(StaffMember.active.find(params[:id]), false)
      redirect_to admin_staff_index_path, notice: "#{staff.email} can no longer approve payouts."
    rescue StaffList::Refused => e
      redirect_to admin_staff_index_path, alert: e.message
    end
  end
end
