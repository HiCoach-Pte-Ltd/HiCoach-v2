require "test_helper"

class CoachRescheduleApiTest < ActionDispatch::IntegrationTest
  def example(name) = Rails.root.join("..", "docs", "api", "examples", name)
  def error_code = response.parsed_body.dig("error", "code")

  def get_options(fixture, as: :daniel, **params)
    id = fixture.is_a?(Symbol) ? lessons(fixture).id : fixture
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/lessons/#{id}/reschedule_options", params: params, headers: auth(as) }
  end

  def send_request(fixture, as: :daniel, **body)
    id = fixture.is_a?(Symbol) ? lessons(fixture).id : fixture
    travel_to(t("2026-12-12 08:45")) { post "/api/v1/coach/lessons/#{id}/reschedule_requests", params: body, headers: auth(as), as: :json }
  end

  test "GET reschedule_options is exactly the example file" do
    get_options(:chloe_today, from: "2026-12-13", scope: "this_lesson")
    assert_response :ok
    assert_equal JSON.parse(example("coach_reschedule_options.json").read), response.parsed_body
  end

  test "a bad or out-of-range from is 422 invalid_date; another scope is 422 invalid_scope" do
    [ "2027-01-15", "2026-12-11", "13-12-2026", "2026-02-30" ].each do |from|
      get_options(:chloe_today, from: from)
      assert_response :unprocessable_entity, from
      assert_equal "invalid_date", error_code
    end
    get_options(:chloe_today, scope: "every_other_week")
    assert_response :unprocessable_entity
    assert_equal "invalid_scope", error_code
  end

  test "a cancelled lesson is 409 not_reschedulable" do
    get_options(:james_wong_cancelled)
    assert_response :conflict
    assert_equal "not_reschedulable", error_code
  end

  test "another coach's lesson, or an id that is no lesson, is not found" do
    [ lessons(:mei_nina_confirmed).id, "not-a-uuid" ].each do |id|
      get_options(id)
      assert_response :not_found
      send_request(id, starts_at: "2026-12-13T09:00:00+08:00")
      assert_response :not_found
    end
  end

  test "POST sends the request and answers 201 with the lesson details" do
    send_request(:chloe_today, starts_at: "2026-12-13T09:00:00+08:00", scope: "this_lesson")
    assert_response :created
    body = response.parsed_body
    assert_equal [ "coach", "waiting", "2026-12-13T09:00:00+08:00" ], body["reschedule"].values_at("requested_by", "status", "new_starts_at")
    assert_equal "2026-12-12T11:00:00+08:00", body.dig("lesson", "starts_at")
    assert_matches_example "coach_lesson.json", body
  end

  test "a starts_at with no offset is Singapore time, whatever the server's zone" do
    send_request(:chloe_today, starts_at: "2026-12-13T09:00:00")
    assert_response :created
    assert_equal t("2026-12-13 09:00"), RescheduleRequest.find(response.parsed_body.dig("reschedule", "id")).new_starts_at
  end

  test "following next_free_date is never refused" do
    CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: Date.new(2027, 1, 2), ends_on: Date.new(2027, 1, 9))
    get_options(:chloe_today, from: "2027-01-02")
    assert_equal "2027-01-10", response.parsed_body["next_free_date"]
    get_options(:chloe_today, from: "2027-01-10")
    assert_response :ok
    get_options(:chloe_today, from: "2027-01-15")
    assert_response :unprocessable_entity
  end

  test "sent again it answers the same and changes nothing; another time is 409 reschedule_waiting" do
    send_request(:chloe_today, starts_at: "2026-12-13T09:00:00+08:00")
    assert_response :created
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
    assert_no_difference("RescheduleRequest.count") { send_request(:chloe_today, starts_at: "2026-12-13T10:00:00+08:00") }
    assert_response :conflict
    assert_equal "reschedule_waiting", error_code
  end

  test "a time not offered is 422 slot_not_offered; no starts_at is 400" do
    send_request(:chloe_today, starts_at: "2026-12-13T08:00:00+08:00")
    assert_response :unprocessable_entity
    assert_equal "slot_not_offered", error_code
    send_request(:chloe_today, starts_at: "not a time")
    assert_response :unprocessable_entity
    send_request(:chloe_today)
    assert_response :bad_request
  end

  test "403 without the coach role" do
    get_options(:chloe_today, as: :lisa)
    assert_response :forbidden
  end
end
