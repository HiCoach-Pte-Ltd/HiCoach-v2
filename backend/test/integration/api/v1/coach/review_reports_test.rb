require "test_helper"
require Rails.root.join("test/support/review_world")

# POST /api/v1/coach/reviews/:id/report: Daniel asks HiCoach to look at a review about him (spec, "Find a
# coach, 14 Dec 2026"). Only a review about the coach signing in; another coach's is not found.
class Api::V1::Coach::ReviewReportsTest < ActionDispatch::IntegrationTest
  include ReviewWorld

  setup { travel_to t("2026-12-14 10:00") }

  def daniel = coach_profiles(:daniel)
  def review = @review ||= make_review(daniel, stars: 1, words: "Rude.")
  def path(id = review.id) = "/api/v1/coach/reviews/#{id}/report"
  def send_report(params = { reason: "We never met." }, headers: auth(:daniel), id: review.id) = post(path(id), params: params, headers: headers, as: :json)
  def error = response.parsed_body["error"]

  test "Daniel reports a review about him: 200 and the line, and the report is kept" do
    send_report
    assert_response :ok
    report = ReviewReport.find_by!(review: review)
    assert_equal({ "line" => "Thanks. HiCoach will look at this review.",
                   "report" => { "line" => "You reported this review. HiCoach will look at it." } }, response.parsed_body)
    assert_equal [ review.id, users(:daniel).id, "We never met." ], [ report.review_id, report.reporter_id, report.reason ]
  end

  test "without a reason, and the same request twice keeps one report" do
    headers = auth(:daniel)
    send_report({}, headers: headers)
    first = response.parsed_body
    send_report({}, headers: headers)
    assert_response :ok
    assert_equal first, response.parsed_body
    assert_equal 1, ReviewReport.where(review: review).count
    assert_nil ReviewReport.find_by!(review: review).reason
  end

  test "another coach's review, or an id that is no review, is not found, and nothing is kept" do
    theirs = make_review(coach_profiles(:mei))
    headers = auth(:daniel)
    [ theirs.id, SecureRandom.uuid, "not-an-id" ].each do |id|
      send_report(headers: headers, id: id)
      assert_response :not_found
      assert_equal [ "not_found", "That review isn't one about you." ], error.values_at("code", "message")
    end
    assert_equal 0, ReviewReport.count
  end

  test "a reason over 300 characters is refused in the API's refusal shape" do
    send_report({ reason: "a" * 301 })
    assert_response :unprocessable_entity
    assert_equal [ "review_reason", "Keep the reason to 300 characters." ], error.values_at("code", "message")
    assert_equal 0, ReviewReport.count
  end

  test "a review staff already hid answers as a live one does, so the coach can't tell, and keeps nothing new" do
    send_report({}, id: make_review(daniel).id)
    live = response.parsed_body
    Reviews::Hide.call(review: review, staff: users(:marcus), reason: "Abuse", now: Time.current)
    send_report
    assert_response :ok
    assert_equal live, response.parsed_body
    assert_equal({ "line" => "Thanks. HiCoach will look at this review.",
                   "report" => { "line" => "You reported this review. HiCoach will look at it." } }, response.parsed_body)
    assert_equal 0, ReviewReport.where(review: review).count
  end

  test "a switched-off coach can't report, and is told why" do
    headers = auth(:daniel)
    users(:daniel).update_columns(switched_off_at: Time.current)
    send_report(headers: headers)
    assert_response :unauthorized
    assert_equal Identity::Access::CODE, error["code"]
    assert_equal 0, ReviewReport.count
  end

  test "signed out, or signed in without the coach role, is refused" do
    post path, params: {}, as: :json
    assert_response :unauthorized
    send_report(headers: auth(:lisa))
    assert_response :forbidden
    assert_equal 0, ReviewReport.count
  end
end
