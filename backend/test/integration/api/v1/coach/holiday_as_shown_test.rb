require "test_helper"

# The coach's own holiday does what its review said, or nothing (Shown). Sat 12 Dec 2026, 8:45 am.
class CoachHolidayAsShownTest < ActionDispatch::IntegrationTest
  API = "/api/v1/coach/holidays".freeze
  DAY = { starts_on: "2026-12-16", ends_on: "2026-12-16" }.freeze

  def daniel = coach_profiles(:daniel)
  def body = response.parsed_body
  def points = daniel.penalty_points.count
  def done = [ Cancellation.count, CoachHoliday.order(:id).pluck(:starts_on, :ends_on), PenaltyPoint.count, Notification.count,
                Lesson.order(:id).pluck(:status), GroupClass.order(:id).pluck(:status) ]

  setup do
    travel_to t("2026-12-12 08:45")
    @daniel = auth(:daniel)
  end

  def lesson_on_wednesday
    create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-16 07:00"), ends_at: t("2026-12-16 08:00"))
  end

  def review(path = "#{API}/preview", **params)
    get path, params: params, headers: @daniel
    assert_response :ok
    body
  end

  def set(asked) = post(API, params: asked.slice("starts_on", "ends_on", "shown"), headers: @daniel, as: :json)

  def assert_nothing_done(&)
    assert_no_changes(-> { done }, &)
    assert_response :conflict
    assert_equal [ "shown_changed", Copy.refusal("holiday_does_other") ], body["error"].values_at("code", "message")
  end

  test "a penalty point the review did not name: nothing is done, and the next review names it" do
    lesson_on_wednesday
    travel_to t("2026-12-15 06:50")
    old = review(**DAY)
    assert_includes old["what_happens"], "No penalty: every lesson is more than 24 hours away."

    travel_to t("2026-12-15 07:10")
    assert_nothing_done { set(old) }
    now = review(**DAY)
    assert_includes now.dig("lessons", 0, "outcome"), "You get 1 penalty point."
    assert_difference(-> { points }, 1) { set(now) }
    assert_response :created
  end

  test "a lesson booked in the dates since is not cancelled unseen, and an older app that sends nothing goes on" do
    old = review(**DAY)
    lesson = lesson_on_wednesday
    assert_nothing_done { set(old) }
    set(old.except("shown"))
    assert_response :created
    assert_equal "cancelled", lesson.reload.status
  end

  test "less credit goes back than the review said: nothing is done" do
    lesson = lesson_on_wednesday
    lesson.update!(reserved_credit_minutes: 60)
    old = review(**DAY)
    lesson.update!(reserved_credit_minutes: 30)
    assert_nothing_done { set(old) }
  end

  test "nothing changed: hours later the old review still sets it, and sent again it is still set" do
    lesson_on_wednesday
    old = review(**DAY)
    travel_to t("2026-12-12 20:00")
    set(old)
    assert_response :created
    assert_no_changes(-> { done }) { set(old) }
    assert_response :created
  end

  test "new dates that would cancel a lesson booked since stop, and the same press again is no change" do
    set(review(**DAY))
    path = "#{API}/#{CoachHoliday.find_by!(starts_on: "2026-12-16").id}"
    longer = { starts_on: "2026-12-16", ends_on: "2026-12-17" }
    old = review("#{path}/change_preview", **longer)
    create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-17 07:00"), ends_at: t("2026-12-17 08:00"))
    change = ->(asked) { patch path, params: longer.merge(shown: asked["shown"]), headers: @daniel, as: :json }
    assert_nothing_done { change.(old) }
    now = review("#{path}/change_preview", **longer)
    change.(now)
    assert_response :ok
    assert_no_changes(-> { done }) { change.(now) }
    assert_response :ok
  end

  test "removing: a lesson that said it is back on, and is too soon by now, stops it" do
    christmas = "#{API}/#{coach_holidays(:daniel_christmas).id}"
    travel_to t("2026-12-23 17:50")
    old = review("#{christmas}/change_preview")
    travel_to t("2026-12-23 18:10")
    assert_nothing_done { delete christmas, params: { shown: old["shown"] }, headers: @daniel, as: :json }
    now = review("#{christmas}/change_preview")
    assert_operator now["back"].size, :<, old["back"].size
    delete christmas, params: { shown: now["shown"] }, headers: @daniel, as: :json
    assert_response :ok
  end

  test "a class made in the dates since is not cancelled unseen" do
    old = review(**DAY)
    GroupClass.create!(coach_profile: daniel, sport: sports(:tennis), title: "Beginners' clinic", starts_at: t("2026-12-16 10:00"),
                       ends_at: t("2026-12-16 11:00"), capacity: 4, location_name: "Kallang Tennis Centre", rates: { "1" => 9000, "2" => 6000 })
    assert_nothing_done { set(old) }
    assert_equal 1, review(**DAY)["classes"].size
  end
end
