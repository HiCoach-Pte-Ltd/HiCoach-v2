module Admin
  # The copy of somebody's data, made from their page when they ask HiCoach for it (Admin::DataCopy).
  class DataCopiesController < BaseController
    # POST /admin/accounts/:account_id/data_copy: a file to send them. Who made it and when is kept (StaffAction).
    def create
      @copy = DataCopy.make(user, by: current_staff, now: Time.current)
      file = render_to_string(:show, layout: false)
      keep_action("Made a copy of the data of #{user.email}", coach: coach)
      send_data file, filename: "hicoach-copy-#{@copy.now.in_time_zone.to_date.iso8601}.html", type: "text/html; charset=utf-8"
    rescue Refused => e
      redirect_to page, **refusal(e)
    end

    private

    # Only someone who has a page in the panel: a coach, or a student (Admin::Students).
    def user = @user ||= coach&.user || Students.all.find(params[:account_id])
    def coach = @coach ||= CoachProfile.includes(:user).find_by(user_id: params[:account_id])
    def page = coach ? admin_coach_path(coach, anchor: "data-copy") : admin_student_path(user, anchor: "data-copy")
  end
end
