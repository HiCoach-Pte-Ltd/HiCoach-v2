module Admin
  # The admin panel for HiCoach staff, at admin.hicoach.app/admin (spec, "Admin panel sign-in").
  # Signed in with its own session cookie entry, separate from the student pages' sign-in. Every
  # page checks the staff list again, so someone removed is out at their next click. Laid out for a
  # computer; kept out of search engines.
  class BaseController < ActionController::Base
    layout "admin"

    # Sign-in attempts are slowed down: this many a minute from one address.
    REQUESTS_A_MINUTE = 30

    before_action :keep_private
    before_action :require_staff
    helper_method :current_staff, :google_client_id, :sg_time

    private

    def keep_private
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
      response.headers["Referrer-Policy"] = "same-origin"
      response.headers["Cache-Control"] = "no-store"
    end

    def current_staff
      return @current_staff if defined?(@current_staff)

      user = session[:staff_user_id] && User.find_by(id: session[:staff_user_id])
      @current_staff = StaffMember.active_user?(user) ? user : nil
    end

    def require_staff
      return if current_staff

      session.delete(:staff_user_id)
      redirect_to admin_sign_in_path
    end

    def sign_in_staff(user)
      reset_session
      session[:staff_user_id] = user.id
      @current_staff = user
    end

    def sign_out_staff
      reset_session
      @current_staff = nil
    end

    # The Google web client id the sign-in button uses; the button is hidden while it isn't set.
    def google_client_id = ENV["GOOGLE_WEB_CLIENT_ID"].presence

    # "Tue 8 Dec, 3:05 pm" in Singapore time.
    def sg_time(time)
      time&.in_time_zone("Asia/Singapore")&.strftime("%a %-d %b %Y, %-l:%M %P")
    end
  end
end
