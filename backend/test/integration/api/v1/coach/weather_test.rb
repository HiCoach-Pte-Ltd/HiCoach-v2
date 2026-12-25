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
    assert_equal "Weather stopped play at 9:20 am: 30 min played. 0.5 credits refunded to Marcus.", body.dig("weather", "line")
    assert_equal 30, body.dig("weather", "waiver", "max_minutes")
    assert_includes body["actions"], "waive"
    assert_not_includes body["actions"], "report_weather"
  end

  test "the lesson details have no weather until it is reported" do
    travel_to(t("2026-12-12 09:25")) { get "/api/v1/coach/lessons/#{lessons(:marcus_today).id}", headers: auth(:daniel) }
    assert_nil response.parsed_body.fetch("weather")
    assert_includes response.parsed_body["actions"], "report_weather"
  end

  test "sent again it answers the same and changes nothing; another time is refused" do
    travel_to(t("2026-12-12 09:25")) do
      post lesson_path(:marcus_today, "weather_report"), params: { stopped_at: "2026-12-12T09:20:00+08:00" }, headers: auth(:daniel), as: :json
      assert_response :created
      assert_same_when_sent_again
      post lesson_path(:marcus_today, "weather_report"), params: { stopped_at: "2026-12-12T09:10:00+08:00" }, headers: auth(:daniel), as: :json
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

  # Lisa's weather report on Chloe's lesson, today 11:00 am to 12:00 pm (spec, 10 Dec 2026).
  def lisa_reports(stopped_at = "2026-12-12 11:20", at: "2026-12-12 11:25")
    Weather::StudentReport.new(users(:lisa), lessons(:chloe_today), stopped_at: stopped_at && t(stopped_at), now: t(at)).call
  end

  def post_answer(fixture, answer, at: "2026-12-12 11:30", as: :daniel)
    travel_to(t(at)) { post lesson_path(fixture, "weather_report/#{answer}"), headers: auth(as), as: :json }
  end

  test "the lesson's details show Lisa's report and the two answers" do
    lisa_reports
    travel_to(t("2026-12-12 11:30")) { get "/api/v1/coach/lessons/#{lessons(:chloe_today).id}", headers: auth(:daniel) }
    assert_response :ok
    body = response.parsed_body
    assert_equal({ "stopped_at" => "2026-12-12T11:20:00+08:00", "reported_by" => "Lisa Moh", "answer_by" => "2026-12-12T13:00:00+08:00",
                   "line" => "Lisa reported that weather stopped play at 11:20 am: 30 min played. If you agree, Lisa gets 30 min of credit back. Your earnings for this lesson don't change.",
                   "answer_by_line" => "Answer by 1:00 pm. If you don't, it is accepted." }, body["student_weather"])
    assert_includes body["actions"], "agree_weather"
    assert_includes body["actions"], "decline_weather"
    assert_not_includes body["actions"], "report_weather"
  end

  test "before the start the line says agreeing cancels the lesson" do
    lisa_reports(nil, at: "2026-12-12 10:00")
    travel_to(t("2026-12-12 10:05")) { get "/api/v1/coach/lessons/#{lessons(:chloe_today).id}", headers: auth(:daniel) }
    assert_equal [ nil, "Lisa asks you to cancel for the weather. If you agree, the lesson is cancelled and Lisa gets 1 h of credit back, "                         "as when you cancel for weather." ],
                 response.parsed_body["student_weather"].values_at("stopped_at", "line")
  end

  test "agreeing records the weather and answers with the lesson's details" do
    lisa_reports
    post_answer(:chloe_today, "agree")
    assert_response :ok
    body = response.parsed_body
    assert_nil body["student_weather"]
    assert_equal [ "2026-12-12T11:20:00+08:00", 30 ], body["weather"].values_at("stopped_at", "unplayed_minutes")
    assert_not_includes body["actions"], "agree_weather"
  end

  test "saying no records nothing, and a second answer is refused" do
    lisa_reports
    post_answer(:chloe_today, "decline")
    assert_response :ok
    assert_nil response.parsed_body["weather"]
    assert_equal "declined", lessons(:chloe_today).reload.student_weather_report.status
    post_answer(:chloe_today, "agree", at: "2026-12-12 11:35")
    assert_response :conflict
    assert_equal "not_waiting", error_code
  end

  test "another coach cannot answer" do
    lisa_reports
    post_answer(:chloe_today, "agree", as: :other_coach)
    assert_response :not_found
    assert lessons(:chloe_today).reload.student_weather_report.waiting?
  end
end
