module Reviews
  # Makes the login's review of a coach, or changes the one it has (one for each coach). stars: 1 to 5;
  # words: up to 600 characters once the spaces around them are cut, and none when blank. Refused
  # (Requests::Refused) while Allowed says no, for stars outside 1 to 5 and for longer words. The same
  # request twice keeps one review, as it was: the unique index decides between two sent at once.
  #
  # Only the login's first review of the coach tells the coach (review_left, "Lisa rated you 5 stars."),
  # unless the coach turned that notice off in the Notifications settings (coach_profiles.review_notices).
  # A change tells nobody, nor a review written again after deleting one, so changing the stars back and
  # forth, or deleting and saving, is never a stream of pushes (Recommended: Claude's choice, 14 Dec 2026).
  #
  # anonymous: whether the writer is hidden from everyone but staff (Joshua, 21 Dec 2026; Shown). true or
  # false, or the form's "1" or "0". Not sent (an older app) keeps a review as it was, so a change made there
  # never puts the name back; a first review then shows the name.
  #
  # changed: which of "stars", "words" and "anonymous" the person changed on their screen; the others stay as they are
  # now, as another phone or tab may have changed them since (nil: all). An older page never puts the name back.
  #
  # The notice of an anonymous review says "A student", and holds neither the author's name nor their id,
  # only writer_mark. A review that turns anonymous takes both out of the notice the coach was sent earlier.
  #
  # A hiding outlives the review (Recommended: Claude's choice, 14 Dec 2026): when the author's last
  # moderation for this coach is a hiding, a review written again after deleting the hidden one starts
  # hidden, with that hiding's staff, time and reason, and the kept moderations are tied to it (no new row).
  # A change keeps the hiding as it is. The author is never told; only staff see that a review is hidden.
  module Write
    # made: the login's first review of the coach, also when that same first save was sent twice.
    Written = Data.define(:review, :made)

    STARS_LINE = "Pick 1 to 5 stars.".freeze
    WORDS_LINE = "Keep your review to #{Review::WORDS_MAX} characters.".freeze

    def self.call(author:, coach:, stars:, words:, now:, anonymous: nil, changed: nil)
      raise Requests::Refused.new("review_not_allowed", Reviews.not_yet(coach)) unless Allowed.call(author: author, coach: coach, now: now)

      stars = Integer(stars.to_s, exception: false) unless stars.is_a?(Integer)
      raise Requests::Refused.new("review_stars", STARS_LINE) unless Review::STARS.cover?(stars)
      raise Requests::Refused.new("review_words", WORDS_LINE) unless words.nil? || words.is_a?(String)

      # A browser sends each line break as two characters but counts it as one against the box's limit;
      # a null character can't be stored at all.
      words = words&.delete("\u0000")&.gsub("\r\n", "\n")&.strip.presence
      raise Requests::Refused.new("review_words", WORDS_LINE) if words && words.length > Review::WORDS_MAX
      BlockedWords.check!(words, code: "review_words")

      # Anything sent that isn't a plain no counts as yes, the side that hides more; nil when it wasn't sent.
      anonymous = ActiveModel::Type::Boolean.new.cast(anonymous)
      Review.transaction do
        review = Review.create_or_find_by!(author_id: author.id, coach_profile_id: coach.id) do |made|
          made.stars = stars
          made.words = words
          made.anonymous = anonymous || false
          hiding = ReviewModeration.latest(author_id: author.id, coach_profile_id: coach.id)
          if hiding&.action == "hidden"
            made.assign_attributes(hidden_at: hiding.created_at, hidden_by_id: hiding.staff_id, hidden_reason: hiding.reason)
          end
        end
        made = review.previously_new_record?
        unless made
          sent = { stars: stars, words: words, anonymous: anonymous.nil? ? review.anonymous : anonymous }
          review.lock!.update!(changed.is_a?(Array) ? sent.select { |field, _| changed.include?(field.to_s) } : sent)
        end
        ReviewModeration.where(author_id: author.id, coach_profile_id: coach.id, review_id: nil).update_all(review_id: review.id) if made
        forget_name(coach, author) if review.anonymous?
        tell(coach, author, review) if made && !review.hidden?
        Written.new(review: review, made: made || (!review.saved_changes? && review.updated_at == review.created_at))
      end
    end

    def self.tell(coach, author, review)
      return unless coach.review_notices
      return if notices(coach, author).exists?

      writer = review.anonymous? ? { writer_mark: writer_mark(coach, author) } : { author_id: author.id, author_name: author.name }
      Notify.record(user: coach.user, kind: "review_left", data: { review_id: review.id, stars: review.stars, **writer })
    end

    # Takes the author out of what the coach was told of them before. The words kept with the notice go too,
    # so it is worded again from what is left ("A student rated you 5 stars.").
    def self.forget_name(coach, author)
      notices(coach, author).where("data->>'author_id' IS NOT NULL").find_each do |notice|
        notice.update!(title: nil, body: nil,
                       data: notice.data.except("author_id", "author_name").merge("writer_mark" => writer_mark(coach, author)))
      end
    end

    # What the coach was told of this author's reviews, by name or not.
    def self.notices(coach, author)
      Notification.where(user: coach.user, kind: "review_left")
                  .where("data->>'author_id' = :id OR data->>'writer_mark' = :mark", id: author.id, mark: writer_mark(coach, author))
    end

    # Tells an anonymous author's notice from another's, so a review deleted and written again tells the coach
    # once. An HMAC under the app's secret: it can't be turned back into who wrote it, nor matched between coaches.
    def self.writer_mark(coach, author)
      key = Rails.application.key_generator.generate_key("review writer mark")
      OpenSSL::HMAC.hexdigest("SHA256", key, "#{coach.id}:#{author.id}")
    end
    private_class_method :tell, :forget_name, :notices, :writer_mark
  end
end
