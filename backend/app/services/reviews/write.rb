module Reviews
  # Makes the login's review of a coach, or changes the one it has (one for each coach). stars: 1 to 5;
  # words: up to 600 characters once the spaces around them are cut, and none when blank. Refused
  # (Requests::Refused) while Allowed says no, for stars outside 1 to 5 and for longer words. The same
  # request twice keeps one review, as it was: the unique index decides between two sent at once.
  #
  # Only a new review tells the coach (review_left, "Lisa rated you 5 stars."), unless the coach turned
  # that notice off in the Notifications settings (coach_profiles.review_notices). A change tells nobody,
  # so changing the stars back and forth is never a stream of pushes (Recommended: Claude's choice,
  # 14 Dec 2026).
  module Write
    Written = Data.define(:review, :made)

    STARS_LINE = "Pick 1 to 5 stars.".freeze
    WORDS_LINE = "Keep your review to #{Review::WORDS_MAX} characters.".freeze

    def self.call(author:, coach:, stars:, words:, now:)
      raise Requests::Refused.new("review_not_allowed", Reviews.not_yet(coach)) unless Allowed.call(author: author, coach: coach, now: now)

      stars = Integer(stars.to_s, exception: false) unless stars.is_a?(Integer)
      raise Requests::Refused.new("review_stars", STARS_LINE) unless Review::STARS.cover?(stars)
      raise Requests::Refused.new("review_words", WORDS_LINE) unless words.nil? || words.is_a?(String)

      words = words&.strip.presence
      raise Requests::Refused.new("review_words", WORDS_LINE) if words && words.length > Review::WORDS_MAX

      review = Review.create_or_find_by!(author_id: author.id, coach_profile_id: coach.id) do |made|
        made.stars = stars
        made.words = words
      end
      made = review.previously_new_record?
      review.update!(stars: stars, words: words) unless made
      tell(coach, author, review) if made
      Written.new(review: review, made: made)
    end

    def self.tell(coach, author, review)
      return unless coach.review_notices

      Notify.record(user: coach.user, kind: "review_left", data: { review_id: review.id, author_name: author.name, stars: review.stars })
    end
    private_class_method :tell
  end
end
