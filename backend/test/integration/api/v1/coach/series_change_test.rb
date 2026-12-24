require "test_helper"

class CoachSeriesChangeApiTest < ActionDispatch::IntegrationTest
  def example(name) = Rails.root.join("..", "docs", "api", "examples", name)
  def error_code = response.parsed_body.dig("error", "code")
  def at_now(&) = travel_to(t("2026-12-12 08:45"), &)

  def get_options(fixture, **params)
    at_now { get "/api/v1/coach/lessons/#{lessons(fixture).id}/reschedule_options", params: params, headers: auth(:daniel) }
  end

  def get_week_options(fixture, scope: "all_later", **params)
    at_now { get "/api/v1/coach/lessons/#{lessons(fixture).id}/week_options", params: { scope: scope, **params }, headers: auth(:daniel) }
  end

  def send_change(fixture, **body)
    at_now { post "/api/v1/coach/lessons/#{lessons(fixture).id}/reschedule_requests", params: body, headers: auth(:daniel), as: :json }
  end

  def marcus_on_sunday_20 = create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))

  test "GET reschedule_options for a period is exactly the example file" do
    marcus_on_sunday_20
    get_options(:chloe_today, scope: "until", until_on: "2027-01-02", from: "2026-12-13")
    assert_response :ok
    assert_equal JSON.parse(example("coach_series_change_options.json").read), response.parsed_body
  end

  test "a period with no until_on, or one that isn't a week of the series, is 422 invalid_date" do
    [ nil, "2027-01-03", "2 Jan" ].each do |until_on|
      get_options(:chloe_today, scope: "until", until_on: until_on)
      assert_response :unprocessable_entity
      assert_equal "invalid_date", error_code
    end
    get_options(:priya_next_sunday, scope: "all_later")
    assert_response :unprocessable_entity
    assert_equal "invalid_scope", error_code
  end

  test "GET week_options for a taken week" do
    marcus_on_sunday_20
    get_week_options(:chloe_today, date: "2026-12-19", starts_at: "2026-12-13T09:00:00+08:00")
    assert_response :ok
    body = response.parsed_body
    assert_equal [ "2026-12-19", "Another time for Sun 20 Dec" ], body.values_at("date", "title")
    assert_equal({ "starts_at" => "2026-12-20T08:00:00+08:00", "ends_at" => "2026-12-20T09:00:00+08:00", "label" => "Sun 20 Dec, 8:00 am" },
                 body["suggestions"].first)
    assert_equal 7, body["days"].size
    get_week_options(:chloe_today, date: "2026-12-20", starts_at: "2026-12-13T09:00:00+08:00")
    assert_response :unprocessable_entity
    assert_equal "invalid_date", error_code
    get_week_options(:chloe_today, date: "2026-12-19", starts_at: "soon")
    assert_response :unprocessable_entity
    assert_equal "slot_not_offered", error_code
    get_week_options(:mei_nina_confirmed, date: "2026-12-19", starts_at: "2026-12-13T09:00:00+08:00")
    assert_response :not_found
  end

  test "POST a period change with a taken week moved: 201 with the Reschedule-sent lines" do
    marcus_on_sunday_20
    send_change(:chloe_today, starts_at: "2026-12-13T09:00:00+08:00", scope: "until", until_on: "2027-01-02",
                              weeks: [ { date: "2026-12-19", choice: "move", starts_at: "2026-12-19T17:00:00+08:00" } ])
    assert_response :created
    r = response.parsed_body["reschedule"]
    assert_equal [ "until", "2027-01-02", [], "waiting" ], r.values_at("scope", "until_on", "skipped_dates", "status")
    assert_equal [ "These weeks: Sat 12 Dec – Sat 2 Jan.",
                   "Chloe's lessons stay on Saturdays at 11:00 am until Lisa answers.",
                   "If Lisa declines or doesn't answer in time, the lesson goes ahead as booked. If Lisa accepts, the reserved credit moves with it." ],
                 r["lines"]
    assert_matches_example "coach_lesson.json", response.parsed_body
  end

  test "POST all later with the taken week skipped names it" do
    marcus_on_sunday_20
    send_change(:chloe_today, starts_at: "2026-12-13T09:00:00+08:00", scope: "all_later")
    assert_response :created
    r = response.parsed_body["reschedule"]
    assert_equal [ "2026-12-19" ], r["skipped_dates"]
    assert_equal [ "This and all future lessons.", "Skipped: Sat 19 Dec." ], r["lines"].first(2)
  end

  test "POST refusals: a move outside the week, a bad week choice, a second change" do
    marcus_on_sunday_20
    send_change(:chloe_today, starts_at: "2026-12-13T09:00:00+08:00", scope: "until", until_on: "2027-01-02",
                              weeks: [ { date: "2026-12-19", choice: "move", starts_at: "2026-12-21T19:00:00+08:00" } ])
    assert_response :unprocessable_entity
    assert_equal "slot_not_offered", error_code
    send_change(:chloe_today, starts_at: "2026-12-13T09:00:00+08:00", scope: "until", until_on: "2027-01-02", weeks: "skip all")
    assert_response :unprocessable_entity
    assert_equal "invalid_date", error_code
    send_change(:chloe_today, starts_at: "2026-12-13T09:00:00+08:00", scope: "all_later")
    assert_response :created
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
    assert_no_difference("RescheduleRequest.count") do
      send_change(:chloe_today, starts_at: "2026-12-13T09:00:00+08:00", scope: "until", until_on: "2027-01-02")
    end
    assert_response :conflict
    assert_equal "reschedule_waiting", error_code
  end

  test "the coach accepts a student's series change; the request list and the endpoint agree" do
    change = RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:lisa), scope: "all_later",
                                       new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"),
                                       created_at: t("2026-12-12 08:00"))
    at_now { get "/api/v1/coach/requests", headers: auth(:daniel) }
    assert_includes response.parsed_body["requests"].map { _1["id"] }, change.id
    at_now { post "/api/v1/coach/reschedule_requests/#{change.id}/accept", headers: auth(:daniel) }
    assert_response :ok
    assert_equal [ "accepted", t("2027-01-03 09:00") ], [ change.reload.status, lessons(:chloe_jan_2).reload.starts_at ]
  end
end
