module Admin
  # Coaches' profiles that students and parents reported (spec, "Reporting a review or a coach's profile"):
  # those waiting, oldest first, and those dealt with. Staff look at the coach's page, change what needs
  # changing there, then mark the report dealt with, as with a chat (ChatReportsController). Nobody is told.
  class ProfileReportsController < BaseController
    LIST_SIZE = 100
    VIEWS = %w[reported dealt_with].freeze

    # GET /profile_reports?view=reported|dealt_with, the second a page at a time (&page=2)
    def index
      @view = VIEWS.include?(params[:view]) ? params[:view] : "reported"
      @reported_count = ProfileReport.not_dealt_with.count
      reports = ProfileReport.includes(:dealt_with_by, reporter: :coach_profile, coach_profile: :user)
      @reports = if @view == "reported" then reports.not_dealt_with.order(:created_at, :id).limit(LIST_SIZE)
      else in_pages(reports.dealt_with.order(dealt_with_at: :desc, id: :desc))
      end
    end

    # POST /profile_reports/:id/dealt_with
    def dealt_with
      marked = ProfileReport.find(params[:id]).deal_with!(current_staff, now: Time.current)
      redirect_back_or_to admin_profile_reports_path, notice: marked ? "Marked as dealt with." : "Already dealt with."
    end
  end
end
