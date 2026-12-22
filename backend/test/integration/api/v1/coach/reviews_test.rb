require "test_helper"
require Rails.root.join("test/support/review_world")

# GET /api/v1/coach/reviews: Daniel's Reviews screen in the app (slice 11, piece 6b; spec, "Find a coach, 14
# Dec 2026"): the reviews about him that students see, the last changed first, 20 a page, each with Report
# or, while his report on it is open, the reported line.
class Api::V1::Coach::ReviewsTest < ActionDispatch::IntegrationTest
  include ReviewWorld

  setup { travel_to t("2026-12-14 10:00") }

  def daniel = coach_profiles(:daniel)
  def body = response.parsed_body
  def screen(page: nil, headers: auth(:daniel)) = get("/api/v1/coach/reviews", params: { page: page }.compact, headers: headers)
  def ids = body["reviews"].pluck("id")

  test "Daniel's reviews, the last changed first, with the rating and the screen's words" do
    older = make_review(daniel, name: "Lisa Moh", stars: 4, words: "Patient with Chloe.", at: 2.days.ago)
    newer = make_review(daniel, name: "Tom Ong", stars: 5, at: 1.hour.ago)
    screen
    assert_response :ok
    assert_matches_example "coach_reviews.json", body
    assert_equal [ newer.id, older.id ], ids
    assert_equal({ "id" => older.id, "author" => "Lisa M.", "stars" => 4, "stars_spoken" => "4 out of 5 stars",
                   "words" => "Patient with Chloe.", "changed" => "Sat 12 Dec", "report" => nil }, body["reviews"].last)
    assert_equal({ "line" => "4.5 (2 reviews)", "spoken" => "Rated 4.5 out of 5 from 2 reviews", "count" => 2 }, body["rating"])
    assert_equal [ "Reviews", "Report", "Report this review", "Tell HiCoach why, if you like. Up to 300 characters.", "Send report", 300,
                   "Older reviews", 1, nil ],
                 body.values_at("title", "report_label", "report_title", "report_hint", "report_send", "reason_max",
                                "older_label", "page", "next_page")
  end

  test "with none, the empty line and No reviews yet" do
    screen
    assert_equal [], body["reviews"]
    assert_equal "No reviews yet", body.dig("rating", "line")
    assert_equal "No reviews yet. Students who have had a lesson with you can rate you from their lesson.", body["empty_line"]
  end

  test "only reviews about Daniel; one staff hid and one by a switched-off author are left out" do
    shown = make_review(daniel)
    make_review(coach_profiles(:mei))
    hidden = make_review(daniel, name: "Sam Lee")
    Reviews::Hide.call(review: hidden, staff: users(:marcus), reason: "Abuse", now: Time.current)
    make_review(daniel, name: "Ben Tay").author.update_columns(switched_off_at: Time.current)
    screen
    assert_equal [ shown.id ], ids
    assert_equal 1, body.dig("rating", "count")
  end

  test "20 a page, then Older reviews opens the next" do
    made = 21.times.map { make_review(daniel, at: _1.minutes.ago) }
    screen
    assert_equal made.first(20).map(&:id), ids
    assert_equal 2, body["next_page"]
    screen(page: 2)
    assert_equal [ made.last.id ], ids
    assert_equal [ 2, nil ], body.values_at("page", "next_page")
    screen(page: "x")
    assert_equal 1, body["page"]
  end

  test "report is set while Daniel's report is open, and null once staff left it" do
    review = make_review(daniel, stars: 1)
    headers = auth(:daniel)
    post "/api/v1/coach/reviews/#{review.id}/report", params: { reason: "We never met." }, headers: headers, as: :json
    assert_equal({ "line" => "You reported this review. HiCoach will look at it." }, body["report"])
    screen(headers: headers)
    assert_equal({ "line" => "You reported this review. HiCoach will look at it." }, body["reviews"].sole["report"])

    Reviews::Leave.call(report: review.reports.sole, staff: users(:marcus), now: Time.current)
    screen(headers: headers)
    assert_nil body["reviews"].sole["report"]
  end

  test "an anonymous review can be reported, and neither the answer nor the list says who wrote it" do
    review = make_review(daniel, name: "Lisa Moh", stars: 1)
    review.update!(anonymous: true)
    headers = auth(:daniel)
    post "/api/v1/coach/reviews/#{review.id}/report", params: { reason: "Who is this?" }, headers: headers, as: :json
    assert_response :ok
    answers = response.body
    screen(headers: headers)
    assert_equal "A student", body["reviews"].sole["author"]
    assert_no_match(/Lisa|Moh|#{review.author_id}/, answers + response.body)
  end

  test "a student login is refused, and so is a switched-off coach" do
    screen(headers: auth(:lisa))
    assert_response :forbidden
    headers = auth(:daniel)
    users(:daniel).update_columns(switched_off_at: Time.current)
    screen(headers: headers)
    assert_response :unauthorized
    assert_equal Identity::Access::CODE, body.dig("error", "code")
  end

  test "the settings give the rating for Settings' Reviews row" do
    make_review(daniel, stars: 4)
    get "/api/v1/coach/settings", headers: auth(:daniel)
    assert_equal "4.0 (1 review)", body["rating_line"]
  end

  test "a new review's notice opens the Reviews screen" do
    notice = Notification.create!(user: users(:daniel), kind: "review_left",
                                  data: { review_id: SecureRandom.uuid, author_id: SecureRandom.uuid, author_name: "Lisa Moh", stars: 5 })
    assert_equal "/settings/reviews", Push::Words.for(notice).address
  end
end
