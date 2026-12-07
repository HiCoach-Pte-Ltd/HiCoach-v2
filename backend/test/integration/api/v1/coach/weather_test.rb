require "test_helper"

class CoachWeatherApiTest < ActionDispatch::IntegrationTest
  def example(name) = Rails.root.join("..", "docs", "api", "examples", name)
  def error_code = response.parsed_body.dig("error", "code")
  def lesson_path(fixture, suffix) = "/api/v1/coach/lessons/#{fixture.is_a?(Symbol) ? lessons(fixture).id : fixture}/#{suffix}"

  def get_options(fixture, at: "2026-12-12 09:25", as: :daniel)
    travel_to(t(at)) { get lesson_path(fixture, "weather_options"), headers: auth(as) }
  end

  def post_report(fixture, params, at: "2026-12-12 09:25", as: :daniel)
    travel_to(t(at)) { post lesson_path(fixture, "weather_report"), params: params, headers: auth(as), as: :json }
  end

  test "the options example is exactly what the endpoint returns" do
    get_options(:marcus_today)
    assert_response :ok
    assert_equal JSON.parse(example("coach_weather_options.json").read), response.parsed_body
  end

  test "before the start the options offer cancelling for weather" do
    get_options(:priya_next_sunday, at: "2026-12-13 06:30")
    assert_response :ok
    assert_equal [ [], "Cancel for weather" ], [ response.parsed_body["stop_times"], response.parsed_body.dig("before_start", "button") ]
    get_options(:priya_next_sunday)
    assert_response :ok
    assert_equal [ nil, "The lesson hasn't started. You can cancel it for weather from 2 hours before it starts." ],
                 response.parsed_body["before_start"].values_at("button", "line")
  end

  test "POST reports weather and answers 201 with the lesson details" do
    post_report(:marcus_today, { stopped_at: "2026-12-12T09:20:00+08:00" })
    assert_response :created
    body = response.parsed_body
    assert_equal "confirmed", body.dig("lesson", "status")
    assert_equal "Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 min of credit back.", body.dig("weather", "line")
    assert_equal 30, body.dig("weather", "waiver", "max_minutes")
    assert_includes body["actions"], "waive"
    assert_not_includes body["actions"], "report_weather"
  end

  test "the lesson details have no weather until it is reported" do
    travel_to(t("2026-12-12 09:25")) { get "/api/v1/coach/lessons/#{lessons(:marcus_today).id}", headers: auth(:daniel) }
    assert_nil response.parsed_body.fetch("weather")
    assert_includes response.parsed_body["actions"], "report_weather"
  end

  test "test_second_call_changes_nothing" do
    travel_to(t("2026-12-12 09:25")) do
      2.times { post lesson_path(:marcus_today, "weather_report"), params: { stopped_at: "2026-12-12T09:20:00+08:00" }, headers: auth(:daniel), as: :json }
    end
    assert_response :conflict
    assert_equal "not_reportable", error_code
    assert_equal [ 1, 1 ], [ WeatherReport.count, Notification.where(kind: "weather_reported").count ]
  end

  test "a time that is not offered is 422 invalid_time; no time is 400" do
    [ "2026-12-12T09:22:00+08:00", "not a time", "" ].each do |value|
      post_report(:marcus_today, { stopped_at: value })
      assert_response :unprocessable_entity, value
      assert_equal "invalid_time", error_code
    end
    post_report(:marcus_today, {})
    assert_response :bad_request
    assert_equal 0, WeatherReport.count
  end

  test "after the lesson's end the options and the report are refused" do
    get_options(:marcus_today, at: "2026-12-12 10:00")
    assert_response :conflict
    assert_equal "not_reportable", error_code
    post_report(:marcus_today, { stopped_at: "2026-12-12T09:20:00+08:00" }, at: "2026-12-12 10:00")
    assert_response :conflict
    assert_equal "not_reportable", error_code
  end

  test "another coach's lesson is not found" do
    get_options(:mei_nina_confirmed)
    assert_response :not_found
    post_report(:mei_nina_confirmed, { stopped_at: "2026-12-14T10:20:00+08:00" })
    assert_response :not_found
    assert_equal "not_found", error_code
    assert_equal 0, WeatherReport.count
  end

  test "403 without the coach role, 401 without a token" do
    post_report(:marcus_today, { stopped_at: "2026-12-12T09:20:00+08:00" }, as: :lisa)
    assert_response :forbidden
    post lesson_path(:marcus_today, "weather_report"), params: { stopped_at: "2026-12-12T09:20:00+08:00" }, as: :json
    assert_response :unauthorized
    assert_equal 0, WeatherReport.count
  end
end
