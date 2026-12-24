require "test_helper"

# A lesson booked in time with credit that has passed its last day since: when it is cancelled free, that credit can't be
# booked with again, unless the coach cancelled. The student's notice, the email with its words and the lesson's page say so.
class CreditsGoneLineTest < ActiveSupport::TestCase
  GONE = "it expired on 8 Dec."
  UNTIL = "to book with until 9 Jan 2027."

  setup { travel_to t("2026-12-05 10:00") }

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)

  def expiring(user = sarah, minutes = 60) = give_credit(user, minutes, expires_on: Date.new(2026, 12, 8))

  def booked(at, hours: 1)
    create_confirmed(learner: :sarah_koh, starts_at: t(at), ends_at: t(at) + hours.hours).tap { Credits::TopUp.call(_1) }.reload
  end

  # What a weekly lesson of Lisa's holds.
  def holds(lesson, batch)
    batch.credit_uses.create!(lesson: lesson, minutes: 60, status: "reserved")
    lesson.update!(reserved_credit_minutes: 60)
  end

  def cancel(lesson, scope: "this_lesson")
    Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: scope, now: Time.current).call
  end

  def told(user, kind) = Notification.where(user: user, kind: kind).order(:created_at).last.then { [ _1.body, Emails::Cancelled.message([ _1 ])&.lines&.first ] }
  def page(lesson, user = sarah) = Student::LessonPage.new(Lesson.find(lesson.id), user, now: Time.current).intro

  test "the coach cancels: the notice, the email and the page say the hour comes back" do
    expiring
    lesson = booked("2026-12-14 13:00")
    assert_equal 60, lesson.reserved_credit_minutes
    travel_to t("2026-12-12 08:45")
    cancel(lesson)
    said = "Daniel cancelled your lesson on Mon 14 Dec, 1:00 pm. Nothing is charged. Your 1 h of credit for the lesson comes back, #{UNTIL}"
    assert_equal [ said, said ], told(sarah, "lesson_cancelled_by_coach")
    assert_equal "Daniel cancelled this lesson on Sat 12 Dec. Nothing is charged. Your 1 h of credit for the lesson comes back, #{UNTIL}", page(lesson)
  end

  test "part of it expired and part not: both are said" do
    expiring(sarah, 30)
    give_credit(sarah, 30)
    lesson = booked("2026-12-14 13:00")
    travel_to t("2026-12-12 08:45")
    cancel(lesson)
    assert_match(/Nothing is charged\. 0\.5 credits refunded, .* left\. The other 30 min comes back too, #{UNTIL}\z/, told(sarah, "lesson_cancelled_by_coach").first)
  end

  test "cancelled while the credit is good: nothing about it being gone, also when it is read after its last day" do
    expiring
    lesson = booked("2026-12-14 13:00")
    travel_to t("2026-12-08 20:00")
    cancel(lesson)
    travel_to t("2026-12-20 08:45")
    [ told(sarah, "lesson_cancelled_by_coach").first, page(lesson) ].each { assert_no_match(/comes? back/, _1) }
  end

  test "weekly lessons from one on: the later ones' credit is said too" do
    batch = expiring(users(:lisa), 180)
    first = lessons(:chloe_today)
    later = first.recurring_series.lessons.where("starts_at > ?", first.starts_at).order(:starts_at).to_a
    [ first, *later.first(2) ].each { holds(_1, batch) }
    travel_to t("2026-12-12 07:30")
    cancel(first, scope: "all_later")
    body = told(users(:lisa), "lesson_cancelled_by_coach").first
    assert_match(/Your 1 h of credit for the lesson comes back, #{UNTIL}.* cancelled too\. Your 2 h of credit for the lessons comes back, #{UNTIL} The weekly lessons have stopped\.\z/, body)
  end

  test "a holiday, and one made longer: each notice says it for the lessons it is about" do
    expiring(sarah, 120)
    booked("2026-12-14 13:00")
    booked("2026-12-15 13:00")
    travel_to t("2026-12-12 08:45")
    day = Date.new(2026, 12, 14)
    Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call
    assert_includes told(sarah, "coach_holiday").first, "Nothing is charged. Your 1 h of credit for the lesson comes back, #{UNTIL}"
    holiday = CoachHoliday.find_by!(coach_profile: daniel, starts_on: day)
    Holidays::Change.new(holiday, starts_on: day, ends_on: day + 1, now: Time.current).call
    assert_equal "Daniel is now away Mon 14 – Tue 15 Dec. Cancelled Tue 15 Dec. Your 1 h of credit for the lesson comes back, #{UNTIL}",
                 told(sarah, "coach_holiday_changed").first
  end

  test "the coach didn't come: the hour comes back; the bank couldn't be reached: it doesn't, and the page says each" do
    expiring
    lesson = booked("2026-12-14 13:00")
    travel_to t("2026-12-12 08:45")
    cancel(lesson)
    lesson.reload.cancellation.update!(reason: "coach_no_show", detail: nil)
    assert_equal "This lesson was cancelled because Daniel didn't show up. Nothing is charged. Your 1 h of credit for the lesson comes back, #{UNTIL}", page(lesson)
    # A failed hold is nobody's doing, so it gives no hour back (Credits::KEPT_REASONS).
    CreditBatch.find_by!(lesson: lesson).destroy!
    lesson.cancellation.update!(reason: "failed_hold", detail: Cancellation::OUT_OF_REACH)
    assert_equal "HiCoach couldn't reach the bank to hold the payment for this lesson, so it's cancelled. Nothing was charged, and nothing is " \
                 "wrong with your card. Your 1 h of credit for the lesson doesn't come back: #{GONE}", page(lesson)
  end

  test "HiCoach switches the coach off: the student reads it, the coach doesn't" do
    expiring
    lesson = booked("2026-12-14 13:00")
    travel_to t("2026-12-12 08:45")
    Admin::AccountSwitches.off(daniel.user, reason: "Asked", by: users(:nina), now: Time.current)
    words = "Nothing is charged. Your 1 h of credit for the lesson doesn't come back: #{GONE}"
    notice = Notification.find_by!(user: sarah, kind: "lesson_cancelled_account_off", lesson: lesson)
    assert_equal "HiCoach cancelled your lesson with Daniel on Mon 14 Dec, 1:00 pm. #{words}", notice.body
    assert_equal "HiCoach cancelled this lesson. #{words}", page(lesson)
    assert Notification.where(user: daniel.user, kind: "lesson_cancelled_account_off").none? { _1.body.to_s.include?("come back") }
  end
end
