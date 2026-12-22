require "test_helper"
require Rails.root.join("test/support/explore_world")
require Rails.root.join("test/support/review_world")

# Reporting from the app: POST /api/v1/student/coaches/:slug/report and .../reviews/:id/report, and what the
# booking screen and the all-reviews screen say can be reported.
class StudentReportsApiTest < ActionDispatch::IntegrationTest
  include ExploreWorld
  include ReviewWorld

  setup do
    travel_to(t("2026-12-14 10:00"))
    @ada = make_coach("Ada Low")
  end

  def lisa = users(:lisa)
  def body = response.parsed_body
  def screens = %w[booking reviews].map { get("/api/v1/student/coaches/ada-low/#{_1}", headers: auth(:lisa)); body }

  test "signed out, both answer 401" do
    post "/api/v1/student/coaches/ada-low/report", params: { reason: "Fake" }
    assert_response :unauthorized
    post "/api/v1/student/coaches/ada-low/reviews/#{make_review(@ada).id}/report"
    assert_response :unauthorized
  end

  test "a profile is reported with a reason, once while it is open, and the screens say so" do
    assert_equal [ [ "Report this coach", "Report Ada's profile", 500, nil ] ] * 2,
                 screens.map { _1.dig("report", "profile").values_at("label", "title", "reason_max", "reported_line") }
    post "/api/v1/student/coaches/ada-low/report", params: { reason: "" }, headers: auth(:lisa)
    assert_response :unprocessable_entity
    assert_equal "invalid_report", body.dig("error", "code")

    2.times { post "/api/v1/student/coaches/ada-low/report", params: { reason: "Not their photo." }, headers: auth(:lisa) }
    assert_response :ok
    reported = "You reported this coach. HiCoach will look at it."
    assert_equal({ "line" => "Thanks. HiCoach will look at this profile.", "reported_line" => reported }, body)
    assert_equal [ [ lisa.id, "Not their photo." ] ], ProfileReport.where(coach_profile: @ada).pluck(:reporter_id, :reason)
    assert_equal [ reported ] * 2, screens.map { _1.dig("report", "profile", "reported_line") }

    ProfileReport.first.deal_with!(users(:marcus), now: Time.current)
    post "/api/v1/student/coaches/ada-low/report", params: { reason: "Still not." }, headers: auth(:lisa)
    assert_equal 2, ProfileReport.count, "once staff dealt with it, a new one opens"
  end

  test "a review is reported with or without a reason; the person's own and another coach's are not found" do
    theirs = make_review(@ada, stars: 1)
    own = Review.create!(coach_profile: @ada, author: lisa, stars: 5, created_at: 1.day.ago, updated_at: 1.day.ago)
    screens.each do |screen|
      assert_equal [ [ theirs.id, true, nil ], [ own.id, false, nil ] ], screen["reviews"].map { _1.values_at("id", "can_report", "reported_line") }
    end

    post "/api/v1/student/coaches/ada-low/reviews/#{theirs.id}/report", params: { reason: "a" * 301 }, headers: auth(:lisa)
    assert_equal [ 422, "review_reason" ], [ response.status, body.dig("error", "code") ]
    post "/api/v1/student/coaches/ada-low/reviews/#{theirs.id}/report", headers: auth(:lisa)
    assert_response :ok
    reported = "You reported this review. HiCoach will look at it."
    assert_equal({ "line" => "Thanks. HiCoach will look at this review.", "reported_line" => reported }, body)
    assert_equal [ [ false, reported ] ] * 2, screens.map { _1["reviews"].first.values_at("can_report", "reported_line") }

    [ own.id, make_review(make_coach("Ben Ong")).id, "nope" ].each do |id|
      post "/api/v1/student/coaches/ada-low/reviews/#{id}/report", headers: auth(:lisa)
      assert_response :not_found
    end
    assert_equal 1, ReviewReport.count
  end
end
