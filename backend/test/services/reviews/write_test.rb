require "test_helper"

# Making, changing and deleting a review, and the coach's notice of a new one. Lisa paid for Chloe's lesson
# with Daniel today, 11:00 am to noon; it is 12:30 pm.
class Reviews::WriteTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def now = t("2026-12-12 12:30")

  def write(stars: 5, words: "Patient with Chloe.", author: lisa, at: now, anonymous: nil)
    Reviews::Write.call(author: author, coach: daniel, stars: stars, words: words, now: at, anonymous: anonymous)
  end

  def refused(code, &)
    error = assert_raises(Requests::Refused, &)
    assert_equal code, error.code
    error
  end

  def notices = Notification.where(user: users(:daniel), kind: "review_left")

  # Lisa's earlier lessons of the sample month are taken out, so Chloe's lesson today is the only one of
  # hers that can have been taught.
  setup do
    travel_to now
    Lesson.where(payer_id: lisa.id).where.not(id: lessons(:chloe_today).id).update_all(status: "cancelled")
  end

  test "Lisa rates Daniel: one review, and Daniel is told with her first name and the stars, by push too" do
    give_phone(users(:daniel))
    with_push do |push|
      written = perform_enqueued_jobs { write }
      assert written.made
      review = Review.find(written.review.id)
      assert_equal [ lisa.id, daniel.id, 5, "Patient with Chloe." ], [ review.author_id, review.coach_profile_id, review.stars, review.words ]

      notice = notices.sole
      assert_equal [ "coach", review.id, "Lisa Moh", 5 ], [ notice.side, notice.data["review_id"], notice.data["author_name"], notice.data["stars"] ]
      message = Push::Words.for(notice)
      assert_equal [ "New review", "Lisa rated you 5 stars.", "/settings/reviews", false, "other" ],
                   [ message.title, message.body, message.address, message.alarm, message.channel ]
      assert_equal [ "Lisa rated you 5 stars." ], push.sent.map { _1.last.body }
    end
  end

  test "one star is said as one star" do
    write(stars: 1)
    assert_equal "Lisa rated you 1 star.", Push::Words.for(notices.sole).body
  end

  test "the same request twice keeps one review and one notice" do
    first = write
    second = write
    assert second.made, "a first save sent twice is told so twice"
    assert_equal first.review.id, second.review.id
    assert_equal 1, Review.where(author: lisa, coach_profile: daniel).count
    assert_equal 1, notices.count
  end

  test "a second review changes the first in place, its last-changed date moves, and Daniel isn't told again" do
    first = write.review
    travel_to t("2026-12-13 09:00")
    changed = write(stars: 3, words: "Late twice.", at: Time.current).review
    assert_equal first.id, changed.id
    review = Review.find(first.id)
    assert_equal [ 3, "Late twice." ], [ review.stars, review.words ]
    assert_equal t("2026-12-13 09:00"), review.updated_at
    assert_equal 1, Review.count
    assert_equal 1, notices.count
  end

  test "words are trimmed, blank words are none, and 600 characters are kept while 601 are refused" do
    assert_equal "Great.", write(words: "  Great.\n ").review.words
    assert_nil write(words: "   ").review.words
    assert_nil write(words: nil).review.words
    assert_equal 600, write(words: " #{'é' * 600} ").review.words.length

    error = refused("review_words") { write(words: "a" * 601) }
    assert_equal "Keep your review to 600 characters.", error.message
    assert_equal 422, error.http_status
    refused("review_words") { write(words: [ "a" ]) }
    assert_equal 600, Review.sole.words.length
  end

  test "stars are a whole number from 1 to 5" do
    [ 0, 6, "0", "6", "4.5", "", nil, "five" ].each do |stars|
      error = refused("review_stars") { write(stars: stars) }
      assert_equal "Pick 1 to 5 stars.", error.message
    end
    assert_equal 4, write(stars: "4").review.stars
    assert_equal 1, Review.count
  end

  test "not before a lesson has been taught, nor after the only one was cancelled" do
    error = refused("review_not_allowed") { write(at: t("2026-12-12 11:30")) }
    assert_equal "You can rate Daniel once a lesson with Daniel has been taught.", error.message
    assert_equal 409, error.http_status

    lessons(:chloe_today).update_columns(status: "cancelled")
    refused("review_not_allowed") { write }
    assert_empty Review.all
    assert_empty notices
  end

  test "a switched-off author can't write" do
    lisa.update_columns(switched_off_at: now)
    refused("review_not_allowed") { write }
    assert_empty Review.all
  end

  test "Daniel turned the notice off: the review is saved and he isn't told" do
    daniel.update!(review_notices: false)
    assert write.made
    assert_empty notices
  end

  test "Daniel isn't told of a review that starts hidden: one written again after staff hid it" do
    daniel.update!(review_notices: false)
    hide(write(stars: 1).review)
    Reviews::Delete.call(author: lisa, coach: daniel)
    daniel.update!(review_notices: true)
    again = write(stars: 1)
    assert_equal [ true, true ], [ again.made, again.review.hidden? ]
    assert_empty notices
  end

  test "deleting, and deleting again" do
    write
    assert Reviews::Delete.call(author: lisa, coach: daniel)
    assert_empty Review.all
    refute Reviews::Delete.call(author: lisa, coach: daniel)
    assert_equal 1, notices.count, "the notice stays as it was said"
    assert_equal "Lisa rated you 5 stars.", Push::Words.for(notices.sole).body

    assert write.made, "a review written again after deleting is new"
    assert_equal 1, notices.count, "but Daniel was told of Lisa's review once already"
  end

  # A hiding outlives the review (Recommended: Claude's choice, 14 Dec 2026).
  def hide(review, at: now) = Reviews::Hide.call(review: review, staff: users(:marcus), reason: "Insults the coach.", now: at)
  def shown_authors = Reviews::Shown.list(daniel, now: Time.current, limit: 5).map(&:author)
  def delete = Reviews::Delete.call(author: lisa, coach: daniel)

  test "a hidden review deleted and written again starts hidden, as staff hid it, and its record is kept" do
    hide(write(stars: 1).review)
    assert delete
    kept = ReviewModeration.sole
    assert_nil kept.review_id, "the record outlives the review"

    again = write(stars: 5, words: "Lovely coach.")
    assert again.made
    review = Review.find(again.review.id)
    assert_equal [ now, users(:marcus).id, "Insults the coach." ], [ review.hidden_at, review.hidden_by_id, review.hidden_reason ]
    assert_empty shown_authors
    assert_equal "No reviews yet", Reviews::Rating.for(daniel).line
    assert_equal [ [ kept.id, review.id ] ], ReviewModeration.pluck(:id, :review_id), "the kept record is tied to the new review, no new row"
    assert_empty Notification.where(user: lisa), "the author isn't told"
    assert_equal 1, notices.count
  end

  test "changing a hidden review keeps it hidden" do
    hide(write(stars: 1).review)
    review = write(stars: 5, words: "Changed my mind.").review.reload
    assert_equal [ 5, now, "Insults the coach." ], [ review.stars, review.hidden_at, review.hidden_reason ]
    assert_empty shown_authors
  end

  test "a review shown again, then deleted and written again, shows as usual" do
    review = write(stars: 1).review
    hide(review)
    Reviews::Show.call(review: review, staff: users(:marcus), now: now + 1.minute)
    delete
    written = write(stars: 4).review.reload
    refute written.hidden?
    assert_equal [ "Lisa M." ], shown_authors
    assert_equal "4.0 (1 review)", Reviews::Rating.for(daniel).line
    assert_equal [ written.id, written.id ], ReviewModeration.order(:created_at).pluck(:review_id)
  end

  # Anonymous reviews (Joshua, 21 Dec 2026): nothing the coach is sent, or that is kept as sent to them, says who.
  def assert_nameless(notice)
    row = notice.reload.attributes.except("user_id").to_json
    [ lisa.id, lisa.email, "Lisa", "Moh", "Chloe" ].each { assert_not_includes row, _1 }
  end

  def listed = NoticeList.new(users(:daniel), now: Time.current).call[:notifications].select { _1[:title] == "New review" }.pluck(:body)

  test "an anonymous review: Daniel is told a student rated him, by push too, with nothing that says who" do
    give_phone(users(:daniel))
    with_push do |push|
      review = perform_enqueued_jobs { write(anonymous: "1") }.review.reload
      assert review.anonymous?
      assert_equal lisa, review.author, "HiCoach still knows who wrote it"
      assert_equal [ "A student rated you 5 stars." ], push.sent.map { _1.last.body }
      assert_equal [ "A student rated you 5 stars." ], listed
      assert_nameless notices.sole
    end
  end

  test "a review that turns anonymous takes the name out of the notice Daniel already has" do
    write
    others = Notify.record(user: users(:daniel), kind: "review_left", data: { review_id: "x", author_id: users(:priya).id, author_name: "Priya Nair", stars: 2 })
    assert_equal [ "Lisa rated you 5 stars.", "Priya rated you 2 stars." ], listed.sort

    write(anonymous: true)
    assert_equal [ "A student rated you 5 stars.", "Priya rated you 2 stars." ], listed.sort
    assert_nameless notices.where.not(id: others.id).sole
  end

  test "a named review deleted and written again anonymously takes the name out too, even with the notice turned off or the review hidden" do
    [ -> { }, -> { daniel.update!(review_notices: false) }, -> { hide(Review.sole) } ].each do |before|
      Review.delete_all
      Notification.delete_all
      daniel.update!(review_notices: true)
      write
      before.call
      delete
      write(anonymous: true)
      assert_nameless notices.sole
    end
  end

  test "an anonymous review deleted and written again, by name or not, doesn't tell Daniel again" do
    write(anonymous: true)
    [ true, false ].each do |anonymous|
      delete
      assert write(anonymous: anonymous).made
      assert_equal [ "A student rated you 5 stars." ], listed
    end
    travel_to now + 1.minute
    lessons(:chloe_today).update_columns(payer_id: users(:priya).id)
    write(author: users(:priya), anonymous: true)
    assert_equal 2, notices.count, "another anonymous writer is told of on their own"
  end

  test "an app that doesn't send the choice keeps it: an anonymous review stays anonymous, a new one shows the name" do
    refute write.review.reload.anonymous?
    write(anonymous: true)
    assert write(stars: 3).review.reload.anonymous?
    refute write(anonymous: "0").review.reload.anonymous?
  end

  test "line breaks count once, as the box counts them, and a null character is dropped" do
    words = ("a" * 40 + "\r\n") * 14 + "a" * 26 # 600 characters as the box counts them
    assert_equal 600, write(words: words).review.reload.words.length
    assert_equal "hithere", write(words: "hi\u0000there").review.reload.words
  end

  test "the database holds stars from 1 to 5, words up to 600 characters, and one review a coach" do
    review = write.review
    refused_by_db = ->(error, &change) { assert_raises(error) { Review.transaction(requires_new: true, &change) } }
    refused_by_db.(ActiveRecord::CheckViolation) { review.update_columns(stars: 0) }
    refused_by_db.(ActiveRecord::CheckViolation) { review.update_columns(stars: 6) }
    refused_by_db.(ActiveRecord::CheckViolation) { review.update_columns(words: "a" * 601) }
    refused_by_db.(ActiveRecord::RecordNotUnique) { Review.insert!({ author_id: lisa.id, coach_profile_id: daniel.id, stars: 2 }) }
    refute Review.new(author: lisa, coach_profile: daniel, stars: 0).valid?
    refute Review.new(author: lisa, coach_profile: daniel, stars: 3, words: "a" * 601).valid?
    assert Review.new(author: lisa, coach_profile: daniel, stars: 3, words: "a" * 600).valid?
  end
end
