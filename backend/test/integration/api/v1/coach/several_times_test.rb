require "test_helper"

# Offering several times in a reschedule, and picking one (decided 7 Dec 2026).
class CoachSeveralTimesApiTest < ActionDispatch::IntegrationTest
  def error_code = response.parsed_body.dig("error", "code")
  def now = t("2026-12-12 08:45")

  def send_times(times, scope: "this_lesson")
    travel_to(now) do
      post "/api/v1/coach/lessons/#{lessons(:chloe_today).id}/reschedule_requests",
           params: { times: times, scope: scope }, headers: auth(:daniel), as: :json
    end
  end

  test "POST times sends several; the lesson details list them" do
    send_times(%w[2026-12-13T09:00:00+08:00 2026-12-16T07:00:00+08:00])
    assert_response :created
    reschedule = response.parsed_body["reschedule"]
    assert_equal "2026-12-13T09:00:00+08:00", reschedule["new_starts_at"]
    assert_equal [ "Sun 13 Dec, 9:00 am", "Wed 16 Dec, 7:00 am" ], reschedule["times"].map { _1["label"] }
    assert_includes reschedule["lines"], "You offered 2 times: Sun 13 Dec, 9:00 am; Wed 16 Dec, 7:00 am. Lisa picks one."
  end

  test "several times for a series change is 422 one_time_for_series; an unreadable time is 422 slot_not_offered" do
    send_times(%w[2026-12-13T09:00:00+08:00 2026-12-16T07:00:00+08:00], scope: "all_later")
    assert_response :unprocessable_entity
    assert_equal "one_time_for_series", error_code
    send_times([ "2026-12-13T09:00:00+08:00", "soon" ])
    assert_response :unprocessable_entity
    assert_equal "slot_not_offered", error_code
  end

  test "POST accept with the time picked moves the lesson there; without one it is 422 pick_a_time" do
    reschedule_requests(:alex_moves_sunday).destroy
    request = RescheduleRequest.create!(lesson: lessons(:alex_next_sunday), requested_by: users(:alex), scope: "this_lesson",
                                        new_starts_at: t("2026-12-13 07:00"), new_ends_at: t("2026-12-13 08:00"), created_at: now)
    [ t("2026-12-13 07:00"), t("2026-12-16 07:00") ].each { request.reschedule_request_times.create!(starts_at: _1, ends_at: _1 + 1.hour) }
    path = "/api/v1/coach/reschedule_requests/#{request.id}/accept"

    travel_to(now) { post path, headers: auth(:daniel), as: :json }
    assert_response :unprocessable_entity
    assert_equal "pick_a_time", error_code

    travel_to(now) { post path, params: { starts_at: "2026-12-16T07:00:00+08:00" }, headers: auth(:daniel), as: :json }
    assert_response :ok
    assert_equal t("2026-12-16 07:00"), lessons(:alex_next_sunday).reload.starts_at
  end
end
