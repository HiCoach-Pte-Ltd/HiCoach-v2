require "test_helper"

# A coach's cancel sheet left open while something changed: the press does what the sheet said, or nothing.
class CoachCancelAsShownTest < ActionDispatch::IntegrationTest
  CHANGED = "What happens when you cancel has changed, so nothing is cancelled yet. Check it and press again.".freeze

  def coach = coach_profiles(:daniel)
  def body = response.parsed_body
  def lesson = lessons(:priya_next_sunday)   # Sun 13 Dec, 8:00 am; free until 24 hours before

  def read(path, at:, **params)
    travel_to(t(at)) { get "/api/v1/coach/#{path}", params: params, headers: auth(:daniel) }
    assert_response :ok
    body
  end

  def press(path, at:, **params)
    travel_to(t(at)) { post "/api/v1/coach/#{path}", params: params, headers: auth(:daniel), as: :json }
  end

  def assert_refused(message)
    assert_response :conflict
    assert_equal [ "shown_changed", message ], body["error"].values_at("code", "message")
  end

  def sheet(at:, reason:, of: lesson, scope: "this_lesson") = read("lessons/#{of.id}/cancellation_preview", at: at, reason: reason, scope: scope)
  def cancel(shown, at:, reason:) = press("lessons/#{lesson.id}/cancellation", at: at, reason: reason, scope: "this_lesson", shown: shown)

  test "the student asked, and the free time ran out: nothing is cancelled until the new cost was shown" do
    with_payments do
      give_card(users(:priya))
      old = sheet(at: "2026-12-12 07:30", reason: "student_asked")
      assert_match(/isn't charged/, old["outcome"].first)
      cancel(old["shown"], at: "2026-12-12 08:30", reason: "student_asked")
      assert_refused(CHANGED)
      assert_equal "confirmed", lesson.reload.status
      assert_nil lesson.cancellation
      assert_not Notification.exists?(kind: "lesson_cancelled_by_coach")

      new = sheet(at: "2026-12-12 08:31", reason: "student_asked")
      assert_match(/is charged S\$80/, new["outcome"].first)
      cancel(new["shown"], at: "2026-12-12 08:32", reason: "student_asked")
      assert_response :ok
      assert_predicate lesson.reload.cancellation, :charged?
      # The answer was lost: the same press again reads the first one.
      assert_same_when_sent_again(at: t("2026-12-12 08:33"))
    end
  end

  test "the student's card is gone, so the money would be owed: nothing is cancelled until the sheet says so" do
    with_payments do
      card = give_card(users(:priya))
      old = sheet(at: "2026-12-12 08:30", reason: "student_asked")
      assert_match(/is charged S\$80/, old["outcome"].first)
      card.update!(status: "disabled")
      cancel(old["shown"], at: "2026-12-12 08:31", reason: "student_asked")
      assert_refused(CHANGED)
      new = sheet(at: "2026-12-12 08:32", reason: "student_asked")
      assert_match(/owes S\$80/, new["outcome"].first)
      cancel(new["shown"], at: "2026-12-12 08:33", reason: "student_asked")
      assert_response :ok
    end
  end

  test "less credit goes back than the sheet said: nothing is cancelled" do
    chloes = lessons(:chloe_dec_19)
    old = sheet(of: chloes, at: "2026-12-12 08:45", reason: "other")
    assert_match(/1 h of credit goes back/, old["outcome"].first)
    chloes.update!(reserved_credit_minutes: 30)
    press("lessons/#{chloes.id}/cancellation", at: "2026-12-12 08:50", reason: "other", scope: "this_lesson", shown: old["shown"])
    assert_refused(CHANGED)
    assert_equal "confirmed", chloes.reload.status
  end

  test "a penalty point nobody was shown isn't given" do
    old = sheet(at: "2026-12-12 07:30", reason: "other")
    cancel(old["shown"], at: "2026-12-12 08:30", reason: "other")
    assert_refused(CHANGED)
    assert_empty coach.penalty_points
    cancel(sheet(at: "2026-12-12 08:31", reason: "other")["shown"], at: "2026-12-12 08:32", reason: "other")
    assert_response :ok
    assert_equal 1, coach.penalty_points.count
  end

  test "a lesson moved since is not cancelled on its new day, and the refusal names it" do
    old = sheet(at: "2026-12-12 07:30", reason: "other")
    assert_equal "2026-12-13T08:00:00+08:00", old["starts_at"]
    lesson.update!(starts_at: t("2026-12-17 15:00"), ends_at: t("2026-12-17 16:00"))
    cancel(old["shown"], at: "2026-12-12 07:50", reason: "other")
    assert_refused("This lesson was moved to Thu 17 Dec, 3:00 pm, so nothing is cancelled yet. Check it and press again.")
    assert_equal "confirmed", lesson.reload.status
    assert_equal "2026-12-17T15:00:00+08:00", sheet(at: "2026-12-12 07:51", reason: "other")["starts_at"]
  end

  test "this and all future lessons: one more week made since is not cancelled unseen" do
    first = lessons(:chloe_dec_19)
    old = sheet(of: first, at: "2026-12-12 08:45", reason: "other", scope: "all_later")
    first.dup.update!(series_usual_starts_at: t("2027-05-01 11:00"), starts_at: t("2027-05-01 11:00"), ends_at: t("2027-05-01 12:00"))
    press("lessons/#{first.id}/cancellation", at: "2026-12-12 08:50", reason: "other", scope: "all_later", shown: old["shown"])
    assert_refused(CHANGED)
    assert_equal "active", first.recurring_series.reload.status
  end

  test "an app that doesn't send what it showed cancels as before" do
    cancel(nil, at: "2026-12-12 08:30", reason: "other")
    assert_response :ok
    assert_equal 1, coach.penalty_points.count
  end

  test "a class: a penalty point nobody was shown isn't given" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    press("group_classes", at: "2026-12-12 08:45", starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
          capacity: 4, min_students: 1, title: "Clinic", rates: [ 1, 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 4000 } })
    it = GroupClass.find(body.dig("group_class", "id"))
    it.places.create!(learner: learners(:marcus), payer: users(:marcus), status: "confirmed")
    shown = ->(at) { read("group_classes/#{it.id}", at: at).dig("group_class", "cancel_choices", 0, "reasons").find { _1["reason"] == "other" }["shown"] }
    cancel = ->(at, said) { press("group_classes/#{it.id}/cancel", at: at, scope: "this_class", reason: "other", shown: said) }

    cancel.call("2026-12-15 08:30", shown.call("2026-12-15 07:30"))
    assert_refused(CHANGED)
    assert_equal [ "open", 0 ], [ it.reload.status, coach.penalty_points.count ]
    cancel.call("2026-12-15 08:32", shown.call("2026-12-15 08:31"))
    assert_response :ok
    assert_equal 1, body["points"]
    assert_same_when_sent_again(at: t("2026-12-15 08:33"))
  end

  test "all future classes: one more week made since is not cancelled unseen" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    press("group_classes", at: "2026-12-12 08:45", starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true,
          location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1, title: "Clinic", rates: [ 1, 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 4000 } })
    first = GroupClass.find(body.dig("group_class", "id"))
    first.places.create!(learner: learners(:marcus), payer: users(:marcus), status: "confirmed")
    all_later = read("group_classes/#{first.id}", at: "2026-12-12 08:46").dig("group_class", "cancel_choices").find { _1["scope"] == "all_later" }
    old = all_later["reasons"].find { _1["reason"] == "other" }["shown"]
    travel_to(t("2026-12-20 08:45")) { GroupClasses::ExtendWeekly.new(first.group_class_series, now: Time.current).call }
    press("group_classes/#{first.id}/cancel", at: "2026-12-12 08:47", scope: "all_later", reason: "other", shown: old)
    assert_refused(CHANGED)
    assert_equal "open", first.reload.status
  end

  test "skipped weeks: a point or another day since, and none of the weeks is skipped" do
    first = lessons(:chloe_dec_19)
    weeks = ->(at) { read("lessons/#{first.id}", at: at).dig("series", "skip_choices").first(2) }
    skip = ->(at, picked) do
      press("series/#{first.recurring_series_id}/skipped_weeks", at: at, dates: picked.pluck("date"), shown: picked.pluck("shown"))
    end
    skip.call("2026-12-18 11:30", weeks.call("2026-12-18 10:30"))
    assert_refused("Something about these weeks has changed, so nothing is skipped yet. Check them and press again.")
    assert_equal "confirmed", first.reload.status
    assert_empty coach.penalty_points

    old = weeks.call("2026-12-18 11:31")
    first.update!(starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
    skip.call("2026-12-18 11:32", old)
    assert_response :conflict
    assert_equal "confirmed", first.reload.status

    skip.call("2026-12-18 11:34", weeks.call("2026-12-18 11:33"))
    assert_response :created
    assert_equal [ "cancelled", 0 ], [ first.reload.status, coach.penalty_points.count ]
    assert_same_when_sent_again(at: t("2026-12-18 11:35"))
  end
end
