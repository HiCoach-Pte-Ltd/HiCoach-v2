require "test_helper"
require "minitest/mock"

# Drafts that are right alone and need a line of each other's once they are in together (the landing rehearsal).
class LandingTogetherTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @sam = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: %w[admin])
    StaffMember.create!(email: @sam.email, user: @sam, approves_payouts: true)
    @lisa = users(:lisa)
    @lisa.update_columns(email: "lisa.old@example.sg", google_uid: "g-old", v1_google_uid: nil, apple_uid: nil)
    @new = User.create!(email: "lisa.new@example.sg", name: "Lisa", google_uid: "g-new", roles: %w[student])
  end

  def change(user, to) = Admin::EmailChanges.change(user, to: to, reason: "Called back", by: @sam, now: Time.current)
  def ready
    join = nil
    perform_enqueued_jobs { join = Admin::OldAccounts.start!(@lisa, email: @new.email, by: @sam, now: Time.current) }
    clear_enqueued_jobs
    assert Identity::OldAccountCode.finish(join, ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/])
    join
  end
  def move(join) = perform_enqueued_jobs { Admin::OldAccounts.move!(join.reload, by: @sam, now: Time.current) }

  # P49 with P54
  test "once staff changed either email, a code typed before moves nothing" do
    [ @lisa, @new ].each_with_index do |user, n|
      join = ready
      change(user, "third#{n}@example.sg")
      assert_raises(Admin::Refused) { Admin::OldAccounts.move!(join.reload, by: @sam, now: Time.current) }
      assert_equal "third#{n}@example.sg", user.reload.email
    end
  end

  test "after a join, staff can give the account its first email back, and nobody else that one" do
    move(ready)
    assert_raises(Admin::Refused) { change(users(:alex), "lisa.old@example.sg") }
    change(@lisa.reload, "lisa.old@example.sg")
    assert_equal @lisa, Identity::SocialLogin.google({ uid: "g-old", email: "lisa.old@example.sg", name: "Lisa", hd: "example.sg" }, adult: true)
  end

  # P54 with S107
  test "the address staff moved an account away from isn't told that an earlier account is closed, until that one closes too" do
    User.create!(email: "lisa.old@example.sg", name: "Lisa", closed_at: 1.year.ago)
    change(@lisa, "third@example.sg")
    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      assert_enqueued_emails(0) { Identity::ClosedSignIn.tell("lisa.old@example.sg") }
      @lisa.reload.update_columns(closed_at: Time.current)
      assert_enqueued_emails(1) { Identity::ClosedSignIn.tell("lisa.old@example.sg") }
    end
  end

  # P49, P54 and S107 each have an email that a closed account's address still gets
  test "each of the three emails to a closed account's address leaves, and no other" do
    @lisa.update_columns(closed_at: Time.current)
    sent = ->(mail) { ActionMailer::Base.deliveries.size.then { |n| mail.deliver_now; ActionMailer::Base.deliveries.size - n } }
    assert_equal [ 1, 1, 1 ], [ AccountMailer.email_changed(@lisa.email, "Lisa"), ClosedMailer.closed(@lisa), OldAccountMailer.moved(@lisa.email, "Lisa") ].map(&sent)
    assert_equal 0, sent.(CodeMailer.password_changed(@lisa))
  end

  # M239, second part, with Q85
  test "a week the payer was never asked to accept, cancelled late in a stop, isn't charged to a card saved after it" do
    sarah = users(:sarah_koh)
    sarah.update!(airwallex_customer_id: "cus_1")
    with_payments do
      travel_to t("2026-12-14 09:00")
      pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: Time.current)
      series = RecurringSeries.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:sarah_koh), payer: sarah, status: "active",
                                       weekday: 2, start_minute: 1200, duration_minutes: 60, starts_on: Date.new(2026, 12, 15), rate_cents: 8000,
                                       coach_confirmed_at: t("2026-12-11 09:00"))
      week = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 20:00"), ends_at: t("2026-12-15 21:00"), recurring_series: series,
                              series_usual_starts_at: t("2026-12-15 20:00"))
      travel_to t("2026-12-15 12:00")
      Lessons::CancelByStudent.new(sarah, week, scope: "this_lesson", now: Time.current).call
      travel 5.minutes
      give_card(sarah)
      travel_to t("2026-12-15 16:00")
      pause.update!(ended_at: Time.current)
      2.times { CardChargesJob.perform_now }
      assert_empty CardPayment.where(lesson: week, status: "charged")
      assert_empty UnpaidCharge.where(lesson: week)
    end
  end

  test "a card page doesn't say that nothing is taken while a lesson cancelled late in the stop is still to charge" do
    sarah = users(:sarah_koh)
    sarah.update!(airwallex_customer_id: "cus_1")
    with_payments do
      travel_to t("2026-12-14 09:00")
      pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: Time.current)
      late = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 20:00"), ends_at: t("2026-12-15 21:00"))
      said = -> { Student::CardPage.new(sarah, now: Time.current).facts_line }
      travel_to t("2026-12-15 12:00")
      Lessons::CancelByStudent.new(sarah, late, scope: "this_lesson", now: Time.current).call
      pause.update!(ended_at: Time.current)
      assert_not_includes said.call, "Nothing is taken"
      CardChargesJob.perform_now
      UnpaidCharge.sole.update!(paid_at: Time.current, paid_to: "coach")
      assert_includes said.call, "Nothing is taken when you add a card."
    end
  end

  # M235 with D79: a lesson the old app was paid for, whose money went back, is on again only by staff's own decision.
  def given_back(lesson) = OldAppRefund.create!(lesson: lesson, amount_cents: 8000, given_back_at: Time.current, given_back_by: @sam)
  def saturdays = %i[chloe_dec_19 chloe_jan_2].map { lessons(_1) }.each { |lesson| lesson.update!(paid_in_old_app: true) }

  test "the coach's holiday goes: a lesson given back stays cancelled and the review says so, one without a mark comes back" do
    travel_to t("2026-12-12 08:45")
    marked, other = saturdays
    CoachHoliday.where(coach_profile: coach_profiles(:daniel)).destroy_all
    Holidays::Set.new(coach_profiles(:daniel), starts_on: Date.new(2026, 12, 18), ends_on: Date.new(2027, 1, 3), now: Time.current).call
    assert_equal [ marked, other ], Lesson.old_app_to_give_back.order(:starts_at).to_a
    mark = given_back(marked)
    change = -> { Holidays::Change.new(CoachHoliday.find_by!(starts_on: "2026-12-18"), now: Time.current) }

    review = change.call.preview
    assert_equal "1 lesson stays cancelled: Chloe, Sat 19 Dec.", review[:staying_line]
    assert_includes review[:what_happens], "A lesson stays cancelled when HiCoach has given back what was paid for it in the old app."
    change.call.call
    assert_equal %w[cancelled confirmed], [ marked, other ].map { _1.reload.status }
    assert_not_includes Notification.where(user: @lisa, kind: "coach_holiday_removed").last.data["back_dates"], "2026-12-19"

    # Marked by mistake: it is to give back again, and still cancelled.
    mark.update!(undone_at: Time.current, undone_by: @sam)
    assert_equal [ marked ], Lesson.old_app_to_give_back.to_a
  end

  test "a mark that was undone keeps nothing cancelled" do
    travel_to t("2026-12-12 08:45")
    marked, = saturdays
    CoachHoliday.where(coach_profile: coach_profiles(:daniel)).destroy_all
    Holidays::Set.new(coach_profiles(:daniel), starts_on: Date.new(2026, 12, 18), ends_on: Date.new(2027, 1, 3), now: Time.current).call
    given_back(marked).update!(undone_at: Time.current, undone_by: @sam)
    Holidays::Change.new(CoachHoliday.find_by!(starts_on: "2026-12-18"), now: Time.current).call
    assert_equal "confirmed", marked.reload.status
  end

  test "the student's own holiday goes: the same, and their review says why" do
    travel_to t("2026-12-12 08:45")
    marked, other = saturdays
    holiday = StudentHolidays::Set.new(@lisa, learners: [ learners(:chloe) ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2027, 1, 9), now: Time.current).call.sole
    assert_equal [ marked, other ], Lesson.old_app_to_give_back.order(:starts_at).to_a
    given_back(marked)
    change = StudentHolidays::Change.new(holiday, by: @lisa, now: Time.current, dates: nil)
    said = Student::HolidayChangeReview.new(change.preview, @lisa, now: Time.current).lines.map(&:detail)
    assert_includes said, "Stays cancelled: HiCoach gave back what was paid for it in the old app."
    StudentHolidays::Change.new(holiday, by: @lisa, now: Time.current, dates: nil).call
    assert_equal %w[cancelled confirmed], [ marked, other ].map { _1.reload.status }
  end

  test "deciding that the coach was there after all: staff read first that the money was given back, and it stays their decision" do
    travel_to t("2026-12-12 08:45")
    lesson = create_confirmed(learner: :chloe, payer: @lisa, paid_in_old_app: true, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    NoShows::Report.new(@lisa, lesson, now: t("2026-12-10 10:20")).call
    NoShows::Answer.new(lesson, agree: true, now: t("2026-12-10 10:30"), by: users(:daniel)).call
    choice = -> { Disagreements::ChargeAfterAll.for(Lesson.find(lesson.id), now: Time.current) }
    assert_nil choice.call.note
    given_back(lesson)
    assert_equal "It went ahead after all: nobody pays for it, S$80 was given back", choice.call.label
    assert_equal "What the old app took for this lesson, S$80, was given back in Stripe on Sat 12 Dec. " \
                 "If it went ahead after all, HiCoach doesn't take it again, and pays Daniel nothing for it.", choice.call.note
    choice.call.call
    line = -> { Admin::LessonMoney.new(Lesson.find(lesson.id)).lines.find { _1.label == "Given back by hand, in Stripe" }.value }
    assert_equal [ "confirmed", "S$80: then the lesson was put on again, and nobody pays for it" ], [ lesson.reload.status, line.call ]
  end
end
