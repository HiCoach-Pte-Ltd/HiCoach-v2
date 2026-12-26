require "test_helper"

# A holiday does what its review said, or nothing (Shown). Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter
# Chloe's lessons with Daniel, who asks for 24 hours to cancel free.
class HolidayAsShownTest < ActionDispatch::IntegrationTest
  API = "/api/v1/student/holidays".freeze
  COACH = "/api/v1/coach/student_holidays".freeze
  CHANGED = "What this changes for your lessons is different now, so nothing is done yet. Check it and press again.".freeze
  DAY = { starts_on: "2026-12-16", ends_on: "2026-12-16" }.freeze

  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def body = response.parsed_body
  def done = [ Cancellation.count, StudentHoliday.pluck(:starts_on, :ends_on), Notification.count ]

  setup do
    travel_to t("2026-12-12 08:45")
    coach_profiles(:daniel).update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    lisa.update!(password: "correct-horse")
    @lisa = auth(:lisa)
  end

  # Chloe's lesson on Wed 16 Dec at 7:00 am.
  def lesson_on_wednesday(at: "07:00")
    from = t("2026-12-16 #{at}")
    create_confirmed(learner: :chloe, payer: lisa, starts_at: from, ends_at: from + 1.hour)
  end

  def review(path = "#{API}/preview", headers: @lisa, **params)
    get path, params: params, headers: headers
    assert_response :ok
    body
  end

  def set(asked, path: API, headers: @lisa, **more)
    post path, params: asked.slice("starts_on", "ends_on", "learner_ids", "learner_id", "shown").merge(more), headers: headers, as: :json
  end

  def assert_changed
    assert_response :conflict
    assert_equal [ "shown_changed", CHANGED ], body["error"].values_at("code", "message")
  end

  test "free cancelling ended since the review: nothing is done, and the next review says what it costs" do
    lesson = lesson_on_wednesday
    travel_to t("2026-12-15 06:50")
    old = review(**DAY)
    assert_equal false, old.dig("lines", 0, "charged")

    travel_to t("2026-12-15 07:10")
    assert_no_changes(-> { done }) { set(old) }
    assert_changed
    now = review(**DAY)
    assert_equal true, now.dig("lines", 0, "charged")
    set(now)
    assert_response :created
    assert lesson.reload.cancellation.charged?
  end

  test "a lesson booked since the review isn't cancelled unseen" do
    old = review(**DAY)
    assert_empty old["lines"]
    lesson = lesson_on_wednesday
    assert_no_changes(-> { done }) { set(old) }
    assert_changed
    assert_equal "confirmed", lesson.reload.status
  end

  test "nothing changed: hours later the old review still does it, and sent again it answers as the first time" do
    lesson_on_wednesday
    old = review(**DAY)
    travel_to t("2026-12-13 20:00")
    set(old)
    assert_response :created
    assert_no_changes(-> { done }) { set(old) }
    assert_response :created
    assert_equal "Your holiday, Wed 16 Dec, is set.", body["notice"]
  end

  test "an older app sends no shown: it is set as before" do
    lesson_on_wednesday
    travel_to t("2026-12-15 06:50")
    old = review(**DAY)
    travel_to t("2026-12-15 07:10")
    set(old.except("shown"))
    assert_response :created
  end

  test "new dates: a lesson booked in the days they add stops it, and one more press does it, also twice" do
    set(review(**DAY))
    path = "#{API}/#{StudentHoliday.sole.id}"
    longer = { starts_on: "2026-12-16", ends_on: "2026-12-17" }
    old = review("#{path}/change_preview", **longer)
    create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-17 07:00"), ends_at: t("2026-12-17 08:00"))
    change = -> { patch path, params: longer.merge(shown: _1["shown"]), headers: @lisa, as: :json }
    assert_no_changes(-> { done }) { change.(old) }
    assert_changed

    now = review("#{path}/change_preview", **longer)
    change.(now)
    assert_response :ok
    assert_no_changes(-> { done }) { change.(now) }
    assert_response :ok
  end

  test "removing: a lesson that said it is back on, and is too soon by now, stops it" do
    set(review(starts_on: "2026-12-19", ends_on: "2026-12-19"))
    path = "#{API}/#{StudentHoliday.sole.id}"
    travel_to t("2026-12-18 10:50")
    old = review("#{path}/change_preview")
    assert_equal "Back on.", old.dig("lines", 0, "detail")

    travel_to t("2026-12-18 11:10")
    assert_no_changes(-> { done }) { delete path, params: { shown: old["shown"] }, headers: @lisa, as: :json }
    assert_changed
    now = review("#{path}/change_preview")
    assert_equal "Stays cancelled: it's less than 24 hours away.", now.dig("lines", 0, "detail")
    delete path, params: { shown: now["shown"] }, headers: @lisa, as: :json
    assert_response :ok
  end

  test "a coach's holiday for one student: nobody is charged for what the coach's review called free" do
    lesson_on_wednesday
    daniel = auth(:daniel)
    asked = { learner_id: chloe.id, **DAY }
    travel_to t("2026-12-15 06:50")
    old = review("#{COACH}/preview", headers: daniel, **asked)
    travel_to t("2026-12-15 07:10")
    assert_no_changes(-> { done }) { set(old, path: COACH, headers: daniel, waive: false) }
    assert_changed
    now = review("#{COACH}/preview", headers: daniel, **asked)
    assert now["waive"]
    set(now, path: COACH, headers: daniel, waive: false)
    assert_response :created
  end
end
