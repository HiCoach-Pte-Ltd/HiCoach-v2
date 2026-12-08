module Admin
  # The staff list: who can sign in to the admin panel (spec, "Admin panel sign-in", 8 Dec 2026).
  class StaffController < BaseController
    # GET /admin/staff
    def index
      @staff = StaffMember.active.includes(:user, :added_by).order(:email)
      @removed = StaffMember.where.not(removed_at: nil).includes(:removed_by).order(removed_at: :desc).limit(50)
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
  end
end
