require "test_helper"

class CoachSeriesApiTest < ActionDispatch::IntegrationTest
  def error_code = response.parsed_body.dig("error", "code")
  def sarah_koh = recurring_series(:sarah_koh_wednesdays)

  def answer(path, as: :daniel, at: t("2026-12-12 08:45"))
    travel_to(at) { post path, headers: auth(as), as: :json }
  end

  test "POST accept returns the refreshed requests, who was told and the weeks skipped" do
    create_confirmed(learner: :marcus, starts_at: t("2026-12-23 19:00"), ends_at: t("2026-12-23 20:00"))
    far = create_request(learner: :marcus, starts_at: t("2027-02-24 19:00"), ends_at: t("2027-02-24 20:00"))
    answer "/api/v1/coach/series/#{sarah_koh.id}/accept"
    assert_response :ok
    body = response.parsed_body
    assert_equal [ [ "Marcus Tan" ], 3, [ "2026-12-23" ] ], body.values_at("declined_names", "requests_waiting", "skipped_dates")
    assert_not_includes body["requests"].map { _1["id"] }, sarah_koh.id
    assert_equal [ "active", "declined" ], [ sarah_koh.reload.status, far.reload.status ]
    assert_nil body["ends_line"]
  end

  test "POST accept says where the series stops when a weekly class starts later at its time" do
    daniel = coach_profiles(:daniel)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    form = { starts_at: "2027-03-10T19:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
             capacity: 2, min_students: 2, title: "Evening clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    GroupClasses::Create.new(daniel, ActionController::Parameters.new(form), now: t("2026-12-12 08:45")).call

    answer "/api/v1/coach/series/#{sarah_koh.id}/accept"
    assert_response :ok
    assert_equal "Sarah's weekly lesson runs from Wed 16 Dec to Wed 3 Mar, 12 lessons. It stops there because your weekly class "                  "Evening clinic has this time from Wed 10 Mar.", response.parsed_body["ends_line"]
    assert_equal Date.new(2027, 3, 3), sarah_koh.reload.ends_on
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
  end

  test "POST decline on a series" do
    answer "/api/v1/coach/series/#{sarah_koh.id}/decline"
    assert_response :ok
    assert_equal [ [], 3, [] ], response.parsed_body.values_at("declined_names", "requests_waiting", "skipped_dates")
    assert_equal "declined", sarah_koh.reload.status
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
  end

  test "another coach's series, or an id that is no series, is not found" do
    other = sarah_koh.dup.tap { _1.update!(coach_profile: coach_profiles(:mei)) }
    answer "/api/v1/coach/series/#{other.id}/accept"
    assert_response :not_found
    assert_equal({ "code" => "not_found", "message" => "That request isn't yours to answer." }, response.parsed_body["error"])
    answer "/api/v1/coach/series/#{SecureRandom.uuid}/decline"
    assert_response :not_found
    assert_equal "waiting_for_coach", other.reload.status
  end

  test "accept sent again answers the same and changes nothing; declining it then is refused" do
    answer "/api/v1/coach/series/#{sarah_koh.id}/accept"
    assert_response :ok
    assert_same_when_sent_again(at: t("2026-12-12 08:45"))
    answer "/api/v1/coach/series/#{sarah_koh.id}/decline"
    assert_response :conflict
    assert_equal "not_waiting", error_code
  end

  test "too late is a 409" do
    answer "/api/v1/coach/series/#{sarah_koh.id}/accept", at: t("2026-12-16 18:00")
    assert_response :conflict
    assert_equal "too_late", error_code
  end

  test "a student cannot answer" do
    answer "/api/v1/coach/series/#{sarah_koh.id}/accept", as: :lisa
    assert_response :forbidden
  end
end
