module Admin
  # Reviews in the admin panel (spec, "Find a coach, 14 Dec 2026"; slice 11, piece 5b): the reported
  # reviews, oldest first, and those dealt with; hiding a review with a reason, showing it again, and
  # leaving a report. Every change goes through Reviews::Hide, Reviews::Show and Reviews::Leave, which do
  # nothing more when the same form comes twice. Any staff member can, as with chat reports. Nobody is
  # told: only staff see that a review is hidden. A coach's reviews are on the coach's page (CoachesController).
  class ReviewsController < BaseController
    LIST_SIZE = 100
    VIEWS = %w[reported dealt_with].freeze
    # A refused reason comes back this long at most, enough for one that was too long; and not at all when it
    # would take more than TYPED_BYTES of the session cookie (emoji and control characters take 6 to 12 bytes
    # each once written into it), so the refusal never overflows the cookie.
    TYPED_MAX = ReviewReport::REASON_MAX * 2
    TYPED_BYTES = 1_500

    # GET /reviews?view=reported|dealt_with, the second a page at a time (&page=2)
    def index
      @view = VIEWS.include?(params[:view]) ? params[:view] : "reported"
      @reported_count = ReviewReport.open.distinct.count(:review_id)
      # A row for each review, however many people reported it.
      reports = ReviewReport.one_a_review.includes(:handled_by, review: [ { author: :coach_profile }, { coach_profile: :user } ])
      @reports = if @view == "reported" then reports.open.order(:created_at, :id).limit(LIST_SIZE)
      else in_pages(reports.where.not(handled_at: nil).order(handled_at: :desc, id: :desc))
      end
      @together = ReviewReport.together(@reports.to_a)
    end

    # POST /reviews/:id/hide {reason, from}
    def hide
      review = Review.find(params[:id])
      ::Reviews::Hide.call(review: review, staff: current_staff, reason: params[:reason], now: Time.current)
      # A colleague may have hidden it from another page since: theirs is the reason that is kept.
      theirs = review.hidden_by != current_staff || review.hidden_reason != ::Reviews.reason(params[:reason])
      return redirect_to(back_to(review), notice: "Review hidden.") unless theirs

      redirect_to back_to(review), alert: "Already hidden by #{review.hidden_by&.name} on #{sg_time(review.hidden_at)}: " \
                                          "#{review.hidden_reason.to_s.delete_suffix('.')}. The reason you typed wasn't kept."
    rescue ::Requests::Refused => e
      # What was typed comes back in that review's reason field.
      flash[:hide_review_id] = review.id
      typed = params[:reason].to_s.first(TYPED_MAX)
      flash[:hide_reason] = typed if typed.to_json.bytesize <= TYPED_BYTES
      redirect_to back_to(review), **refusal(e, field: :reason)
    end

    # POST /reviews/:id/show_again {from}
    def show_again
      review = Review.find(params[:id])
      ::Reviews::Show.call(review: review, staff: current_staff, now: Time.current)
      shown = review.moderations.where(action: "shown").order(:created_at).last
      redirect_to back_to(review), notice: shown.nil? || shown.staff == current_staff ? "Review shown again."
                                           : "Already shown again by #{shown.staff.name} on #{sg_time(shown.created_at)}."
    end

    # POST /review_reports/:id/leave {from}
    def leave
      report = ReviewReport.find(params[:id])
      ::Reviews::Leave.call(report: report, staff: current_staff, now: Time.current)
      # Another staff member may have dealt with it from an older page (a hiding closes it as "hidden").
      redirect_to back_to(report.review), notice: report.reload.outcome == "left" ? "Report left." : "Already dealt with."
    end

    private

    # A form on the coach's page sends from=coach and comes back to its reviews; otherwise the reported list.
    def back_to(review)
      params[:from] == "coach" ? admin_coach_path(review.coach_profile_id, anchor: "reviews") : admin_reviews_path
    end
  end
end
