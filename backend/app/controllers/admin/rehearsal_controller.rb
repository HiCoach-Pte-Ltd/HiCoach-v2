module Admin
  # The way in to the rehearsal site, and from there to a person's own pages (RehearsalSite). Not found on any other.
  class RehearsalController < BaseController
    include RequestConnection

    skip_before_action :require_staff, only: :create
    before_action { head :not_found unless RehearsalSite.on? }
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { connection }, only: :create,
               with: -> { redirect_to admin_sign_in_path, alert: "Too many tries. Wait a minute and try again." }

    # POST /admin/sign_in/rehearsal {code}
    def create
      return redirect_to(admin_sign_in_path, alert: "That isn't the code. Copy it again from Cloud Shell.") unless RehearsalSite.code?(text_param(:code))

      sign_in_staff(RehearsalSite.staff)
      redirect_to admin_root_path
    end

    # POST /admin/students/:id/open_as: HiCoach's pages as this person sees them, beside the staff sign-in. It isn't
    # written in the security log: the person didn't sign in.
    def open_as
      user = Students.all.find(params[:id])
      ::Identity::Access.check!(user)
      session[:user_id] = user.id
      session[:password_stamp] = user.authenticatable_salt
      session[:access_stamp] = ::Identity::Access.stamp(user)
      redirect_to student_home_page_path
    rescue ::Identity::Access::Refused => e
      redirect_to admin_student_path(user), alert: e.message
    end
  end
end
