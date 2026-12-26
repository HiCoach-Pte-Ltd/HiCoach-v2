module Admin
  # Closing a day for a coach who can't, from the coach's page (Admin::CoachDays).
  class CoachDaysController < BaseController
    # POST /coaches/:coach_id/closed_day {date, reason}: date as the page's box sends it, with what is booked (CoachDays::Day)
    def create
      redirect_to page, notice: CoachDays.new(coach, now: Time.current).close(text_param(:date), reason: text_param(:reason), by: current_staff)
    rescue Refused => e
      redirect_to page, **refusal(e)
    end

    private

    def coach = @coach ||= CoachProfile.includes(:user).find(params[:coach_id])

    def page = admin_coach_path(coach, anchor: "close-day")
  end
end
