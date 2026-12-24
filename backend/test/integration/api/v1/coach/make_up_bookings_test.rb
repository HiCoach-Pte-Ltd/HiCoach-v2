require "test_helper"

# The coach accepts another time for a skipped week in the app, at the time picked (spec, "Picking
# another time for a skipped week", 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa asked for two times
# for Chloe's lesson that Daniel's holiday skipped on Sat 26 Dec.
class CoachMakeUpBookingsApiTest < ActionDispatch::IntegrationTest
  def now = t("2026-12-12 08:45")
  def lisa = users(:lisa)

  setup do
    week = SkippedWeeks.for_user(lisa, now: now).find { _1.starts_at == t("2026-12-26 11:00") }
    @times = Student::SkippedWeekPage.new(week, lisa, now: now).days.flat_map(&:slots).first(2).map { Time.zone.iso8601(_1.value) }
    @lesson = SkippedWeeks::Ask.new(lisa, week, times: @times, now: now).call.lesson
  end

  def accept(params = {})
    travel_to(now) { post "/api/v1/coach/bookings/#{@lesson.id}/accept", params: params, headers: auth(:daniel), as: :json }
  end

  test "the Requests list carries the times and the week it makes up" do
    travel_to(now) { get "/api/v1/coach/requests", headers: auth(:daniel) }
    entry = response.parsed_body["requests"].find { _1["id"] == @lesson.id }
    assert_equal "booking", entry["kind"]
    assert_equal "Instead of Chloe's Sat 26 Dec lesson, which was skipped.", entry["make_up_line"]
    assert_equal @times.map(&:iso8601), entry["times"].map { _1["starts_at"] }
    assert_equal [ true, true ], entry["times"].map { _1["free"] }
  end

  test "accepting needs a time picked, and books the one picked" do
    accept
    assert_equal "pick_a_time", response.parsed_body.dig("error", "code")
    accept(starts_at: @times.last.iso8601)
    assert_response :ok
    assert_equal [ "confirmed", @times.last ], [ @lesson.reload.status, @lesson.starts_at ]

    # Its own page still says which lesson it replaces, and any other lesson's page says nothing.
    line = lambda do |lesson|
      travel_to(now) { get "/api/v1/coach/lessons/#{lesson.id}", headers: auth(:daniel) }
      response.parsed_body.fetch("make_up_line")
    end
    assert_equal "Instead of Chloe's Sat 26 Dec lesson, which was skipped.", line.(@lesson)
    assert_nil line.(lessons(:chloe_dec_19))
  end
end
