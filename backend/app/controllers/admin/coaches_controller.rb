module Admin
  # Coaches in the admin panel (spec, "Admin panel sign-in", coaches piece, Decided 9 Dec 2026): the
  # list, and one coach's page with the verified badge, penalty points, sports, photo and video, and every
  # review of the coach (slice 11, piece 5b; the changes are Admin::ReviewsController's).
  class CoachesController < BaseController
    LIST_SIZE = 100
    VIEWS = %w[all hidden verified].freeze
    # The coach's page lists the newest reviews, shown and hidden, then a link to every one (?reviews=all).
    REVIEWS_SHOWN = 20
    # The coach's page shows this many of the latest earnings.
    EARNINGS_SHOWN = 5

    # GET /coaches?view=all|hidden|verified&q=
    def index
      @view = VIEWS.include?(params[:view]) ? params[:view] : "all"
      @query = params[:q].to_s.strip
      @now = Time.current
      scope = CoachProfile.includes(:user, :penalty_points, coach_sports: :sport)
      scope = scope.where.not(verified_at: nil) if @view == "verified"
      if @query.present?
        like = "%#{CoachProfile.sanitize_sql_like(@query)}%"
        scope = scope.where(user_id: User.where("name ILIKE :q OR email ILIKE :q", q: like).select(:id))
      end
      # Hidden coaches are found among those with a point in the last 14 days: older points have reset.
      if @view == "hidden"
        recent = PenaltyPoint.standing.where(given_at: (@now - PenaltyPoint::RESET_AFTER)..@now).select(:coach_profile_id)
        scope = scope.where(id: recent)
      end
      coaches = scope.order(created_at: :desc).limit(@view == "hidden" ? nil : LIST_SIZE).to_a
      coaches = coaches.select { _1.hidden_from_search?(@now) } if @view == "hidden"
      @coaches = coaches
    end

    # GET /coaches/:id
    def show
      @coach = CoachProfile.includes(:user, coach_sports: :sport).find(params[:id])
      @now = Time.current
      @points = @coach.penalty_points.includes(:lesson, :group_class, :added_by, :removed_by).order(given_at: :desc)
      @verifications = @coach.verifications.includes(:staff).order(created_at: :desc)
      @wallet = Coach::Wallet.new(@coach, now: @now).call
      @other_sports = Sport.order(Arel.sql("lower(name)"))
      reviews = @coach.reviews.includes({ author: :coach_profile }, :hidden_by, :reports, moderations: :staff).order(updated_at: :desc, id: :desc)
      @reviews_count = @coach.reviews.count
      @all_reviews = params[:reviews] == "all"
      @reviews = @all_reviews ? reviews : reviews.limit(REVIEWS_SHOWN)
    end
  end
end
