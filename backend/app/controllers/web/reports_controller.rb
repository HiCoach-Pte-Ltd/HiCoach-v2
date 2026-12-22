module Web
  # Reporting a coach's profile or one review of them, hicoach.app/daniel-reyes/report (spec, "Reporting a
  # review or a coach's profile"): the form, then back to the coach's page it was opened from (return_to) with
  # the line saying it was sent. Signed out, the page asks for a sign-in first and comes back to the form. A coach who
  # isn't there, a review that doesn't show, and what is the person's own are "not found".
  class ReportsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action :find_coach
    before_action -> { redirect_to(form_path, status: :see_other) unless current_user }, only: :create

    # GET /:slug/report?review=&return_to=
    def show = prepare

    # POST /:slug/report {review, reason, return_to}
    def create
      flash[:report_sent] =
        if params[:review].present?
          ::Reviews::Report.call(review: @review, reporter: current_user, reason: params[:reason], now: Time.current).line
        else
          ::ProfileReports.call(coach: @coach, reporter: current_user, reason: params[:reason], now: Time.current)
        end
      redirect_to back_path, status: :see_other
    rescue ::Requests::Refused => e
      @error = e.message
      @reason = params[:reason] if params[:reason].is_a?(String)
      prepare
      render :show, status: :unprocessable_entity
    end

    private

    def find_coach
      @coach = ::Student::ReviewPage.coach(params[:slug])
      return not_found unless @coach

      @reports = ::Student::Reports.new(@coach, current_user)
      return (not_found if @reports.profile_state == :own) if params[:review].blank?

      # A form sent about a review staff hid meanwhile is answered as any other (Reviews::Report).
      reviews = Review.where(coach_profile_id: @coach.id)
      reviews = reviews.shown unless action_name == "create"
      @review = reviews.find_by(id: params[:review].to_s)
      not_found unless @review && @reports.review_state(@review.id) != :own
    end

    def prepare
      @back = back_path
      @state = @review ? @reports.review_state(@review.id) : @reports.profile_state
      @shown = ::Reviews::Shown.one(@review, now: Time.current) if @review
    end

    # Only the coach's own pages: they are the ones that show the line.
    def back_path
      back = safe_return_path(params[:return_to]).to_s
      [ "/#{@coach.slug}", "/#{@coach.slug}/reviews" ].include?(back.split("?").first) ? back : "/#{@coach.slug}"
    end

    def form_path = "/#{@coach.slug}/report?#{{ review: params[:review].presence, return_to: back_path }.compact.to_query}"
    helper_method :form_path
  end
end
