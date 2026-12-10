require "test_helper"

class CoachStudentsAwayApiTest < ActionDispatch::IntegrationTest
  def away(query = "")
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/students_away#{query}", headers: auth(:daniel) }
    assert_response :ok
    response.parsed_body
  end

  test "GET /api/v1/coach/students_away has the shape of docs/api/examples/coach_students_away.json" do
    StudentHoliday.create!(learner: learners(:marcus), starts_on: "2026-12-16", ends_on: "2026-12-20", set_by: users(:marcus))
    made = create_confirmed(learner: :marcus, starts_at: t("2026-12-17 05:00"), ends_at: t("2026-12-17 06:00"), status: "cancelled")
    Cancellation.create!(lesson: made, reason: "student_holiday", inside_window: false, cancelled_by: users(:marcus), cancelled_at: t("2026-12-11 09:00"))
    body = away
    assert_matches_example "coach_students_away.json", body
    assert_equal [ "2026-12", "lost", "2026-12-14" ], [ body["period"], body["summary"]["tone"], body["selected"] ]
  end

  test "the month asked for is answered" do
    assert_equal "January 2027", away("?period=2027-01")["title"]
  end

  test "it is for coaches only" do
    get "/api/v1/coach/students_away"
    assert_response :unauthorized
    get "/api/v1/coach/students_away", headers: auth(:lisa)
    assert_response :forbidden
  end
end
