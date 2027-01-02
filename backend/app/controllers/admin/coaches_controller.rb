module Admin
  # Coaches in the admin panel (spec, "Admin panel sign-in", coaches piece, Decided 9 Dec 2026): the
  # list, and one coach's page with the verified badge, penalty points, sports, photo and video, and every
  # review of the coach (slice 11, piece 5b; the changes are Admin::ReviewsController's).
  class CoachesController < BaseController
    LIST_SIZE = 100
    VIEWS = %w[all hidden verified].freeze
    # The coach's page lists the newest reviews, shown and hidden, then a link to every one (?reviews=all).
    REVIEWS_SHOWN = 20
    # The coach's page shows this many of the latest earnings, and of the latest withdrawals.
    EARNINGS_SHOWN = 5

    include SearchedList

    helper_method :moves_with

    # GET /coaches?view=all|hidden|verified
    def index
      @view = VIEWS.include?(params[:view]) ? params[:view] : "all"
      @query = params[:q].to_s.strip
      @now = Time.current
      scope = CoachProfile.includes(:user, :penalty_points, coach_sports: :sport)
      scope = scope.where.not(verified_at: nil) if @view == "verified"
      scope = scope.where(user_id: People.search(@query).select(:id)) if @query.present?
      # Hidden coaches are found among those with a point in the last 14 days: older points have reset.
      if @view == "hidden"
        recent = PenaltyPoint.standing.where(given_at: (@now - PenaltyPoint::RESET_AFTER)..@now).select(:coach_profile_id)
        scope = scope.where(id: recent)
      end
      @coaches = scope.order(created_at: :desc)
      @coaches = @view == "hidden" ? @coaches.select { _1.hidden_from_search?(@now) } : @coaches.limit(LIST_SIZE).load
      @taught = Coach::TaughtTime.counts(@coaches.map(&:id), now: @now)
    end

    # GET /coaches/:id
    def show
      @coach = CoachProfile.includes(:user, coach_sports: :sport).find(params[:id])
      @now = Time.current
      @taught = Coach::TaughtTime.new(@coach, now: @now).rows
      @points = @coach.penalty_points.includes(:lesson, :group_class, :added_by, :removed_by).order(given_at: :desc)
      @verifications = @coach.verifications.includes(:staff).order(created_at: :desc)
      @id_sent_at = @coach.id_pictures.waiting.minimum(:sent_at)
      @all_withdrawals = params[:withdrawals] == "all"
      @wallet = Coach::Wallet.new(@coach, now: @now).call(every_withdrawal: @all_withdrawals)
      @withdrawals_count = @coach.withdrawals.count
      @earnings_count = @coach.coach_earnings.count
      @other_sports = Sport.order(Arel.sql("lower(name)"))
      reviews = @coach.reviews.includes({ author: :coach_profile }, :hidden_by, { reports: { reporter: :coach_profile } }, moderations: :staff).order(updated_at: :desc, id: :desc)
      @reviews_count = @coach.reviews.count
      @all_reviews = params[:reviews] == "all"
      @reviews = @all_reviews ? reviews : reviews.limit(REVIEWS_SHOWN)
    end

    private

    # What is booked on a listing and goes to the other sport with it, for the question before "Move".
    def moves_with(listing)
      side = ListingComparison.new(@coach, now: @now).side(listing.sport)
      booked = { "lesson to come" => side.lessons_to_come, "weekly lesson" => side.weekly_lessons, "class to come" => side.classes_to_come }
      moves = booked.filter_map { |word, count| count == 1 ? "1 #{word}" : "#{count} #{word.sub(/lesson|class/) { _1.pluralize }}" if count.positive? }
      "#{moves.any? ? "#{moves.to_sentence} #{booked.values.sum == 1 ? 'moves' : 'move'} with it." : 'Nothing is booked on it.'} Packages and unused credit for it move too. You can move it back."
    end
  end
end
