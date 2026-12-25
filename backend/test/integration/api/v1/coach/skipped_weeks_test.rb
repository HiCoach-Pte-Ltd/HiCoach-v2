require "test_helper"

class CoachSkippedWeeksApiTest < ActionDispatch::IntegrationTest
  def example(name) = Rails.root.join("..", "docs", "api", "examples", name)
  def error_code = response.parsed_body.dig("error", "code")

  def skip_week(series, date, as: :daniel)
    id = series.is_a?(Symbol) ? recurring_series(series).id : series
    travel_to(t("2026-12-12 08:45")) do
      post "/api/v1/coach/series/#{id}/skipped_weeks", params: { date: date }, headers: auth(as), as: :json
    end
  end

  test "POST /api/v1/coach/series/:id/skipped_weeks answers 201 with exactly the example" do
    skip_week(:ravi_mondays, "2027-01-18")
    assert_response :created
    assert_equal JSON.parse(example("coach_series_week_skipped.json").read), response.parsed_body
  end

  test "several weeks in one call" do
    travel_to(t("2026-12-12 08:45")) do
      post "/api/v1/coach/series/#{recurring_series(:ravi_mondays).id}/skipped_weeks",
           params: { dates: %w[2027-01-18 2027-01-25] }, headers: auth(:daniel), as: :json
    end
    assert_response :created
    assert_equal %w[2027-01-18 2027-01-25], response.parsed_body["dates"]
    assert_equal "Ravi Nair's Mon 18 Jan and Mon 25 Jan lessons are skipped. Ravi Nair is told and can pick another time for each of those weeks.",
                 response.parsed_body["line"]
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
  end

  test "dates that are not a list of dates, or an empty list, is 400 bad_request" do
    [ [], "2027-01-18", [ 5 ] ].each do |dates|
      travel_to(t("2026-12-12 08:45")) do
        post "/api/v1/coach/series/#{recurring_series(:ravi_mondays).id}/skipped_weeks", params: { dates: dates }, headers: auth(:daniel), as: :json
      end
      assert_response :bad_request, dates.inspect
    end
  end

  test "sent again it answers the same and changes nothing; a week skipped for another reason is refused" do
    skip_week(:ravi_mondays, "2027-01-18")
    assert_response :created
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
    SeriesWeek.find_by!(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00")).update!(reason: "holiday")
    skip_week(:ravi_mondays, "2027-01-18")
    assert_response :conflict
    assert_equal "not_skippable", error_code
  end

  test "a date that is not a week of the series is 422 invalid_date" do
    skip_week(:ravi_mondays, "2027-01-19")
    assert_response :unprocessable_entity
    assert_equal "invalid_date", error_code
  end

  test "no date is 400 bad_request" do
    travel_to(t("2026-12-12 08:45")) do
      post "/api/v1/coach/series/#{recurring_series(:ravi_mondays).id}/skipped_weeks", params: {}, headers: auth(:daniel), as: :json
    end
    assert_response :bad_request
  end

  test "another coach's series, or an id that is no series, is not found" do
    skip_week(:ravi_mondays, "2027-01-18", as: :other_coach)
    assert_response :not_found
    assert_equal [ "not_found", "That weekly lesson isn't in your schedule." ], response.parsed_body["error"].values_at("code", "message")
    refute SeriesWeek.exists?(usual_starts_at: t("2027-01-18 19:00"))
    [ "6f1c2b9e-0000-4000-8000-000000000000", "not-a-uuid" ].each do |id|
      skip_week(id, "2027-01-18")
      assert_response :not_found, id
    end
  end

  test "403 without the coach role, 401 without a token" do
    skip_week(:ravi_mondays, "2027-01-18", as: :lisa)
    assert_response :forbidden
    post "/api/v1/coach/series/#{recurring_series(:ravi_mondays).id}/skipped_weeks", params: { date: "2027-01-18" }, as: :json
    assert_response :unauthorized
  end
end
