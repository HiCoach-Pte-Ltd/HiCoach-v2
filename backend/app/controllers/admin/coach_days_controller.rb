module Admin
  # Cancelling a coach's day for them, from the coach's page (Admin::CoachDays).
  class CoachDaysController < BaseController
    # POST /coaches/:coach_id/cancelled_day {date, reason}
    def create
      day = CoachDays.new(coach, now: Time.current).cancel(text_param(:date), reason: text_param(:reason), by: current_staff)
      redirect_to page, notice: "Cancelled #{day.line} on #{Copy.day(day.date)}. The students have been told."
    rescue Refused => e
      redirect_to page, **refusal(e)
    end

    private

    def coach = @coach ||= CoachProfile.includes(:user).find(params[:coach_id])

    def page = admin_coach_path(coach, anchor: "cancel-day")
  end
end
