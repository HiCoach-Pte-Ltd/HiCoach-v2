module Admin
  # HiCoach's own figures for one month (MonthFigures), for staff named to approve payouts: on the page, and as a file for
  # the bookkeeper.
  class MonthController < BaseController
    # GET /admin/month, ?month=2026-12, and month.csv
    def show
      @approver = StaffMember.approves_payouts?(current_staff)
      return render(formats: :html, status: :forbidden) unless @approver

      this_month = Time.current.to_date.beginning_of_month
      @first = MonthFigures.first_month || this_month
      month = MonthFigures.month_from(text_param(:month)) || this_month
      @figures = MonthFigures.new(month.clamp(@first, this_month))
      @earlier = @figures.month.prev_month if @figures.month > @first
      @later = @figures.month.next_month if @figures.month < this_month
      respond_to do |format|
        format.html
        format.csv { send_data @figures.to_csv, filename: "hicoach-#{@figures.month.strftime('%Y-%m')}.csv", type: "text/csv" }
      end
    end
  end
end
