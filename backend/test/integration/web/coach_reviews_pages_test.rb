require "test_helper"
require Rails.root.join("test/support/review_world")

# The reviews students see (spec, "Find a coach, 14 Dec 2026"; slice 11, piece 5): the rating and the newest
# 5 on a coach's booking page, hicoach.app/daniel-reyes, and every one on hicoach.app/daniel-reyes/reviews,
# 20 a page. Signed in or out alike. Mon 14 Dec 2026, 10:00 am; Daniel teaches tennis at S$80 an hour.
class WebCoachReviewsPagesTest < ActionDispatch::IntegrationTest
  include ReviewWorld

  PAGE = "/daniel-reyes".freeze
  REVIEWS = "/daniel-reyes/reviews".freeze
  NOW = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 10:00")

  setup do
    travel_to NOW
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  def daniel = coach_profiles(:daniel)
  def items = css_select("li.web-review-item")
  def authors = css_select("li.web-review-item .web-review-author").map(&:text)

  # count reviews, the newest first: Ana1 Tan's is the newest.
  def make_reviews(count)
    (1..count).map { |n| make_review(daniel, name: "Ana#{n} Tan", stars: 4, at: NOW - n.hours) }
  end
  def shown(range) = range.map { "Ana#{_1} T." }

  test "signed out, the booking page has the rating at the top and the newest reviews, as Lisa M. and nothing more of her" do
    Review.create!(coach_profile: daniel, author: users(:lisa), stars: 5, words: "Patient with Chloe.\nAlways on time.", updated_at: NOW - 1.day)
    make_review(daniel, name: "Ben Ong", stars: 4, at: NOW)

    get PAGE
    assert_response :ok
    rating = css_select(".web-book-coach p.web-rating").sole
    assert_select rating, "a.web-rating-link[href='#book-reviews'] span[aria-hidden=true]", "4.5 (2 reviews)"
    assert_select rating, ".web-sr", "Rated 4.5 out of 5 from 2 reviews"

    section = css_select("section#book-reviews").sole
    assert_select section, "h2", "Reviews"
    assert_equal [ "Ben O.", "Lisa M." ], authors
    lisa = items.last
    assert_select lisa, ".web-review-changed", "Sun 13 Dec"
    assert_select lisa, ".web-review-stars .web-sr", "5 out of 5 stars"
    assert_select lisa, ".web-review-stars svg", 5
    assert_equal "Patient with Chloe.\nAlways on time.", css_select(lisa, ".web-review-words").sole.text, "the line break kept"
    assert_select items.first, ".web-review-words", 0
    assert_select section, "a.web-reviews-all", 0, "no Show all reviews with 5 or fewer"
    assert_not_includes response.body, "Lisa Moh"
    assert_not_includes response.body, users(:lisa).email
  end

  test "signed in, the same, in the band" do
    make_review(daniel, stars: 5)
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: PAGE }
    follow_redirect!
    assert_response :ok
    assert_select "header.web-head p.web-rating span[aria-hidden=true]", "5.0 (1 review)"
    assert_equal [ "Ana L." ], authors
  end

  test "with no reviews the page says No reviews yet, links nowhere and has no section" do
    get PAGE
    assert_select ".web-book-coach p.web-rating.web-rating-none", "No reviews yet"
    assert_select "a.web-rating-link", 0
    assert_select "#book-reviews", 0
  end

  test "the newest 5 show, and Show all reviews opens the reviews page only with more" do
    make_reviews(6)
    get PAGE
    assert_equal shown(1..5), authors
    assert_select "#book-reviews a.web-reviews-all[href='#{REVIEWS}']", "Show all reviews"
  end

  test "the reviews page lists every review 20 at a time, newest first, with Older reviews for the next" do
    make_reviews(23)
    get REVIEWS
    assert_response :ok
    assert_select "title", "Reviews of Daniel Reyes · HiCoach"
    assert_select "main h1", "Reviews"
    assert_select "a.web-head-back[href='#{PAGE}']", "Book Daniel"
    assert_select ".web-reviews-page p.web-rating span[aria-hidden=true]", "4.0 (23 reviews)"
    assert_equal shown(1..20), authors
    older = css_select("a.web-button").find { _1.text == "Older reviews" }
    assert_equal "#{REVIEWS}?page=2", older["href"]

    get older["href"]
    assert_equal shown(21..23), authors
    assert_empty css_select("a.web-button").select { _1.text == "Older reviews" }

    get "#{REVIEWS}?page=5"
    assert_redirected_to REVIEWS, "an old link past the last page opens the first"
    get "#{REVIEWS}?page[]=2"
    assert_response :ok
  end

  test "the reviews page with none says No reviews yet, with the way to book" do
    get REVIEWS
    assert_response :ok
    assert_select ".web-reviews-page .web-empty .web-empty-title", "No reviews yet"
    assert_select ".web-reviews-page .web-empty a.web-button[href='#{PAGE}']", "Book a lesson"
    assert_empty items
  end

  test "a review staff hide, or of an author switched off, leaves the rating and both pages at once" do
    hidden = make_review(daniel, name: "Hid Den", stars: 1, at: NOW - 1.minute)
    off = make_review(daniel, name: "Off Line", stars: 1, at: NOW - 2.minutes)
    make_review(daniel, name: "Ben Ong", stars: 5, at: NOW - 3.minutes)
    get PAGE
    assert_equal [ "Hid D.", "Off L.", "Ben O." ], authors

    Reviews::Hide.call(review: hidden, staff: users(:marcus), reason: "Abuse", now: NOW)
    off.author.update_columns(switched_off_at: NOW)
    get PAGE
    assert_equal [ "Ben O." ], authors
    assert_select ".web-book-coach p.web-rating span[aria-hidden=true]", "5.0 (1 review)"
    get REVIEWS
    assert_equal [ "Ben O." ], authors
  end

  test "an address the coach used before opens the reviews under the current one" do
    CoachProfileOldSlug.create!(coach_profile: coach_profiles(:daniel), slug: "coach-daniel")
    get "/coach-daniel/reviews"
    assert_redirected_to "/daniel-reyes/reviews"
  end

  test "a switched-off coach, or a coach that isn't there, is not found" do
    users(:daniel).update_columns(switched_off_at: NOW)
    get REVIEWS
    assert_response :not_found
    get "/no-such-coach/reviews"
    assert_response :not_found
  end
end
