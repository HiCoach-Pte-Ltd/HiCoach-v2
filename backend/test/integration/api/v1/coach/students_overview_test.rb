require "test_helper"

class CoachStudentsOverviewApiTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)

  def student(learner, payer, for_coach: coach)
    CoachStudent.create!(coach_profile: for_coach, payer: payer, learner: learner, joined_on: Date.new(2026, 9, 1))
  end

  def overview
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/students/overview", headers: auth(:daniel) }
    assert_response :ok
    response.parsed_body
  end

  test "GET /api/v1/coach/students/overview matches docs/api/examples/coach_students_overview.json" do
    student(learners(:chloe), users(:lisa))
    student(learners(:priya), users(:priya))
    CreditBatch.create!(payer: users(:lisa), coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 180,
                        added_at: t("2026-11-01 10:00"), expires_on: Date.new(2027, 11, 30))
    body = overview
    assert_matches_example "coach_students_overview.json", body
    chloe = body["students"].find { _1["name"] == "Chloe" }
    assert_equal [ "Lisa Moh pays", users(:lisa).id, "Lisa" ], chloe.values_at("payer_line", "payer_id", "payer_first_name")
    assert_equal [ { "line" => "Lisa has 3 h of tennis credit left, expires 30 Nov 2027", "package_used" => nil } ], chloe["credit"]
    assert_equal "2 students", body["count_line"]
  end

  test "another coach's students never show" do
    student(learners(:chloe), users(:lisa))
    student(learners(:nina), users(:nina), for_coach: coach_profiles(:mei))
    names = overview["students"].map { _1["name"] }
    assert_equal [ "Chloe" ], names
  end

  test "no students yet" do
    assert_equal({ "count_line" => "0 students", "packages_on_offer" => false, "students" => [] }, overview)
  end

  test "the overview is for coaches only" do
    get "/api/v1/coach/students/overview"
    assert_response :unauthorized
    get "/api/v1/coach/students/overview", headers: auth(:lisa)
    assert_response :forbidden
  end
end
