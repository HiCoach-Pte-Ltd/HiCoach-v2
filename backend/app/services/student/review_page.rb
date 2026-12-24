module Student
  # Rating a coach, hicoach.app/home/reviews/<slug> (spec, "Find a coach, 14 Dec 2026"; slice 11,
  # piece 4): the stars and a few words, or the review the login already wrote, to change or delete; or,
  # before a lesson has been taught, why not yet. "Rate Daniel" on a taught lesson's page and on the
  # coach's card on Home opens it (link). Every sentence is written here; the view shows it as given.
  class ReviewPage
    PATH = "/home/reviews".freeze
    STARS_LEGEND = "Your rating".freeze
    WORDS_LABEL = "A few words, if you like".freeze
    WORDS_HINT = "Up to #{Review::WORDS_MAX} characters.".freeze
    ANONYMOUS_LABEL = "Post anonymously".freeze
    SAVE_LABEL = "Save review".freeze
    DELETE_LABEL = "Delete review".freeze
    # Deleting asks first: it can't be undone.
    DELETE_QUESTION = "Delete your review?".freeze
    DELETE_LINE = "Your stars and words are deleted. This can't be undone.".freeze
    KEEP_LABEL = "Keep it".freeze
    CHANGE_LABEL = "Change your review".freeze
    BOOK_LABEL = "Book a lesson".freeze

    # A link to the page: where it goes and what it says.
    Link = Data.define(:path, :label)

    def self.path(coach) = "#{PATH}/#{coach.slug}"

    # "Rate Daniel", or "Change your review" once there is one; nil while the login can't rate the coach.
    def self.link(user, coach, now:) = links(user, [ coach ], now: now)[coach.id]

    # The same for each of these coaches, { coach id => Link }, without the ones the login can't rate.
    def self.links(user, coaches, now:)
      ids = Reviews::Allowed.coach_ids(author: user, coaches: coaches, now: now)
      return {} if ids.empty?

      written = Review.where(author_id: user.id, coach_profile_id: ids).pluck(:coach_profile_id)
      coaches.select { ids.include?(_1.id) }.to_h do |coach|
        [ coach.id, Link.new(path: path(coach), label: written.include?(coach.id) ? CHANGE_LABEL : "Rate #{Copy.first_name(coach.user.name)}") ]
      end
    end

    # The coach of the address, if other people can reach them; else nil, read as "not found".
    def self.coach(slug)
      coach = CoachProfile.includes(:user).find_by(slug: slug.to_s)
      coach if coach && Identity::Access.bookable?(coach)
    end

    def self.saved_notice(written, coach)
      written.made ? "Thanks. Your review of #{Copy.first_name(coach.user.name)} is saved." : "Your review is changed."
    end

    def self.deleted_notice(coach) = "Your review of #{Copy.first_name(coach.user.name)} is deleted."

    attr_reader :coach

    def initialize(user, coach, now:)
      @user = user
      @coach = coach
      @now = now
    end

    def coach_first_name = Copy.first_name(coach.user.name)
    def coach_name = coach.user.name
    def coach_photo_url = coach.photo_link
    def path = self.class.path(coach)

    # Under the heading, beside the coach's photo, as on a lesson's page: the coach's name alone.
    def about = coach_name
    def who_line = nil

    # Before a lesson has been taught: the way on, the coach's booking page (BOOK_LABEL).
    def booking_path = "/#{coach.slug}"

    def allowed? = Reviews::Allowed.call(author: @user, coach: coach, now: @now)
    def refusal = Reviews.not_yet(coach)

    def review = defined?(@review) ? @review : (@review = Review.find_by(author_id: @user.id, coach_profile_id: coach.id))

    def title = "Rate #{coach_first_name}"

    # "You rated Daniel 4 stars. Last changed Mon 14 Dec.", once there is a review.
    def written_line
      return unless review

      "You rated #{coach_first_name} #{Reviews.stars(review.stars)}. Last changed #{Copy.past_day(review.updated_at, @now)}."
    end

    # Under "Post anonymously": who still sees the name. On a review that shows it now, that the coach may have
    # read it already, since hiding it can't undo that.
    def anonymous_hint
      line = "#{coach_first_name} and everyone else see \"#{Reviews::Shown::ANONYMOUS}\" in place of your name. HiCoach staff can still see who wrote it."
      review && !review.anonymous? ? "#{line} #{coach_first_name} may already have seen your name on this review." : line
    end

    # The five choices, as each reads to a screen reader: [1, "1 star"] to [5, "5 stars"].
    def star_choices = Review::STARS.map { [ _1, Reviews.stars(_1) ] }
    def words_max = Review::WORDS_MAX
  end
end
