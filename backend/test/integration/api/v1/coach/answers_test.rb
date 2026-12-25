require "test_helper"

class CoachAnswersApiTest < ActionDispatch::IntegrationTest
  def error_code = response.parsed_body.dig("error", "code")

  def answer(path, as: :daniel, at: t("2026-12-12 08:45"))
    travel_to(at) { post path, headers: auth(as), as: :json }
  end

  test "POST accept returns the refreshed requests and who was told" do
    answer "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/accept"
    assert_response :ok
    assert_equal [ [ "Priya Lim" ], 2 ], response.parsed_body.values_at("declined_names", "requests_waiting")
    assert_equal [ recurring_series(:sarah_koh_wednesdays).id, reschedule_requests(:alex_moves_sunday).id ],
                 response.parsed_body["requests"].map { _1["id"] }
    assert_equal "confirmed", lessons(:james_wu_request).reload.status
  end

  test "POST decline on a booking" do
    answer "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/decline"
    assert_response :ok
    assert_equal [ [], 3 ], response.parsed_body.values_at("declined_names", "requests_waiting")
    assert_equal "declined", lessons(:james_wu_request).reload.status
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
  end

  test "another coach's booking is not found" do
    answer "/api/v1/coach/bookings/#{lessons(:mei_nina_request).id}/accept"
    assert_response :not_found
    assert_equal "not_found", error_code
  end

  test "a refusal is a 409 with the API's message" do
    l = create_request(learner: :marcus, starts_at: t("2027-01-18 19:00"), ends_at: t("2027-01-18 20:00"))
    answer "/api/v1/coach/bookings/#{l.id}/accept"
    assert_response :conflict
    assert_equal({ "code" => "held_by_series",
                   "message" => "Ravi Nair's weekly lesson on Mondays holds this time. Move or cancel that week's lesson first." },
                 response.parsed_body["error"])
  end

  test "accept sent again answers the same and changes nothing; declining it then is refused" do
    answer "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/accept"
    assert_response :ok
    # Who was told the time is taken is said the first time only.
    assert_same_when_sent_again(at: t("2026-12-12 08:46"), except: [ "declined_names" ])
    assert_equal [], response.parsed_body["declined_names"]
    answer "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/decline"
    assert_response :conflict
    assert_equal "not_waiting", error_code
    assert_equal "confirmed", lessons(:james_wu_request).reload.status
  end

  test "a booking the student took back before the first press arrived is still refused" do
    lessons(:james_wu_request).update!(status: "cancelled")
    %w[accept decline].each do |choice|
      answer "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/#{choice}"
      assert_response :conflict, choice
      assert_equal "not_waiting", error_code
    end
  end

  test "too late is a 409" do
    answer "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/accept", at: t("2026-12-15 17:00")
    assert_response :conflict
    assert_equal "too_late", error_code
  end

  test "POST accept on Alex Tan's reschedule moves the lesson" do
    answer "/api/v1/coach/reschedule_requests/#{reschedule_requests(:alex_moves_sunday).id}/accept"
    assert_response :ok
    assert_equal [ [], 3 ], response.parsed_body.values_at("declined_names", "requests_waiting")
    assert_equal t("2026-12-13 07:00"), lessons(:alex_next_sunday).reload.starts_at
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
    answer "/api/v1/coach/reschedule_requests/#{reschedule_requests(:alex_moves_sunday).id}/decline"
    assert_response :conflict
  end

  test "POST decline on Alex Tan's reschedule" do
    answer "/api/v1/coach/reschedule_requests/#{reschedule_requests(:alex_moves_sunday).id}/decline"
    assert_response :ok
    assert_equal "declined", reschedule_requests(:alex_moves_sunday).reload.status
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
  end

  test "the coach's own proposal is not the coach's to answer" do
    own = RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:daniel), scope: "this_lesson",
                                    new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"))
    answer "/api/v1/coach/reschedule_requests/#{own.id}/accept"
    assert_response :not_found
    assert_equal "That request isn't yours to answer.", response.parsed_body.dig("error", "message")
    assert_equal "waiting", own.reload.status
  end

  test "a series change from the student is answered here too" do
    change = RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:lisa), scope: "all_later",
                                       new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"))
    answer "/api/v1/coach/reschedule_requests/#{change.id}/decline"
    assert_response :ok
    assert_equal "declined", change.reload.status
  end

  test "another coach's reschedule request is not found" do
    answer "/api/v1/coach/reschedule_requests/#{reschedule_requests(:alex_moves_sunday).id}/accept", as: :other_coach
    assert_response :not_found
  end

  test "403 without the coach role, 401 without a token" do
    answer "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/accept", as: :lisa
    assert_response :forbidden
    post "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/accept"
    assert_response :unauthorized
  end
end
