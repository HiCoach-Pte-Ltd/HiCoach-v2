module Admin
  # "Move to the email they use now", on a student's page (Admin::OldAccounts).
  class OldAccountsController < BaseController
    # POST /admin/students/:student_id/old_account {email}
    def create
      act do
        OldAccounts.start!(student, email: text_param(:email), by: current_staff, now: Time.current)
        "A code is on its way to #{student.email}. Ask #{student.name} to follow the email."
      end
    end

    # PATCH /admin/students/:student_id/old_account {join_id}
    def update
      act do
        OldAccounts.move!(join, by: current_staff, now: Time.current)
        "Done. #{student.reload.name} signs in with #{student.email} now, and finds the lessons and credit there. Tell them."
      end
    end

    # DELETE /admin/students/:student_id/old_account {join_id}
    def destroy
      act { OldAccounts.stop!(join, by: current_staff, now: Time.current) && "Stopped. Nothing was moved." }
    end

    private

    def student = @student ||= Students.all.find(params[:student_id])
    def join = AccountJoin.where(first: student).find(params[:join_id])

    def act
      redirect_to admin_student_path(student, anchor: "old-account"), notice: yield
    rescue Refused => e
      redirect_to admin_student_path(student, anchor: "old-account"), **refusal(e)
    end
  end
end
