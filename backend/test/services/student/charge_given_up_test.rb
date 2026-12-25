require "test_helper"

# What the lesson's page and History say of a cancelled lesson whose charge never came and no longer
# will: it was left 30 days ago (Payments::Charge::LATE_CHARGE_FOR), or staff had stopped the cards and there was none.
class Student::ChargeGivenUpTest < ActiveSupport::TestCase
  def sarah = users(:sarah_koh)

  setup do
    travel_to t("2026-12-14 09:00")
    Payments.gateway = Payments::Fake.new
    sarah.update!(airwallex_customer_id: "cus_1")
  end

  teardown { Payments.gateway = nil }

  def lesson(**attributes) = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-14 20:00"), ends_at: t("2026-12-14 21:00"), **attributes)
  def cancel(lesson) = Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
  def call_off(lesson) = Lessons::CancelByCoach.new(coach_profiles(:daniel), lesson, reason: "weather", scope: "this_lesson", now: Time.current).call
  def intro(lesson) = Student::LessonPage.new(Lesson.find(lesson.id), sarah, now: Time.current).intro
  def paid(lesson) = Student::PaymentLine.new(Lesson.find(lesson.id), sarah).call

  # Nothing takes the money meanwhile: her account is off, say.
  def a_month_later
    travel_to t("2027-01-14 09:00")
    CardChargesJob.perform_now
    assert_empty CardPayment.where(status: "charged")
    assert_empty UnpaidCharge.all
  end

  test "a late cancellation says it is charged while the charge can still come, and that nothing was once it can't" do
    give_card(sarah)
    travel 1.minute
    booked = lesson
    cancel(booked)
    assert_equal "You cancelled this lesson on Mon 14 Dec. It was a late cancellation, so the lesson is charged.", intro(booked)
    a_month_later
    assert_equal "You cancelled this lesson on Mon 14 Dec. It was a late cancellation, but nothing was charged to your card.", intro(booked)
    assert_equal "Not charged through HiCoach", paid(booked)
  end

  test "weather: the same, and the credit that came is still said" do
    give_card(sarah)
    travel 1.minute
    rained = lesson(starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
    call_off(rained)
    assert_equal "Daniel cancelled this lesson for the weather on Mon 14 Dec. S$80 is charged to your card. " \
                 "1 credit refunded, 1 left for booked or new lessons with Daniel.", intro(rained)
    a_month_later
    assert_equal "Daniel cancelled this lesson for the weather on Mon 14 Dec. Nothing was charged to your card. " \
                 "1 credit refunded, 1 left for booked or new lessons with Daniel.", intro(rained)
  end

  test "called off while the cards were stopped, by somebody never set up to pay by card: nothing was charged, from the first day" do
    sarah.update!(airwallex_customer_id: nil)
    Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: 1.hour.ago)
    late, rained = lesson, lesson(starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
    cancel(late)
    call_off(rained)
    assert_match(/It was a late cancellation, but nothing was charged to your card\.\z/, intro(late))
    assert_match(/Nothing was charged to your card\. 1 credit refunded/, intro(rained))
  end

  test "her card had stopped when it was called off: a new one within 30 days still pays, so it isn't said that nothing was charged" do
    give_card(sarah)
    travel 1.minute
    late, rained = lesson, lesson(starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
    sarah.payment_cards.sole.update!(status: "disabled", replaced_at: Time.current)
    cancel(late)
    call_off(rained)
    [ late, rained ].each { assert_no_match(/othing was charged/, intro(_1)) }
    travel_to t("2027-01-14 09:00")
    [ late, rained ].each { assert_match(/othing was charged to your card/, intro(_1)) }
    travel_to t("2026-12-15 09:00")
    give_card(sarah)
    CardChargesJob.perform_now
    assert_equal [ late.id, rained.id ].sort, CardPayment.where(status: "charged", charged_cents: 8000).pluck(:lesson_id).sort
  end

  test "her first card came only after it was called off: that card is never charged for it" do
    booked = lesson
    cancel(booked)
    assert_match(/but nothing was charged to your card/, intro(booked))
    travel 1.day
    give_card(sarah)
    CardChargesJob.perform_now
    assert_match(/but nothing was charged to your card/, intro(booked))
    assert_empty CardPayment.all
    assert_empty UnpaidCharge.all
  end

  test "credit the coach gave back for it is still said, and the other parent reads whose card it was" do
    give_card(sarah)
    travel 1.minute
    booked = lesson
    cancel(booked)
    booked.reload.cancellation.update!(waived_minutes: 30, waived_at: Time.current)
    a_month_later
    assert_match(/but nothing was charged to your card\. Daniel gave credit back: 0\.5 credits refunded/, intro(booked))
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
    GuardianLink.create!(parent: tom, learner: booked.learner)
    assert_match(/but nothing was charged to Sarah's card\./, Student::LessonPage.new(Lesson.find(booked.id), tom, now: Time.current).intro)
  end

  test "part of it paid with credit: that credit is used, and the card's part never came" do
    give_card(sarah)
    travel 1.minute
    booked = lesson(reserved_credit_minutes: 30)
    cancel(booked)
    a_month_later
    assert_match(/but nothing was charged to your card\.\z/, intro(booked))
    assert_match(/\A0\.5 credits used/, paid(booked))
  end

  test "credit for all of it, a charge that came, one that is owed and one whose answer was lost keep their words" do
    give_card(sarah)
    travel 1.minute
    by_credit, charged, owed, lost = 4.times.map { lesson(starts_at: t("2026-12-14 12:00") + _1.hours, ends_at: t("2026-12-14 13:00") + _1.hours, reserved_credit_minutes: _1.zero? ? 60 : 0) }
    [ by_credit, charged, owed, lost ].each { cancel(_1) }
    card = sarah.payment_cards.sole
    CardPayment.create!(lesson: charged, payer: sarah, payment_card: card, amount_cents: 8000, charged_cents: 8000, status: "charged", intent_id: "int_1", settled_at: Time.current)
    UnpaidCharge.create!(lesson: owed, payer: sarah, amount_cents: 8000, reason: "declined")
    CardPayment.create!(lesson: lost, payer: sarah, payment_card: card, amount_cents: 8000, status: "needs_action", intent_id: "int_2")
    travel_to t("2027-01-14 09:00")
    [ by_credit, charged, owed, lost ].each { assert_match(/so the lesson is charged\.\z/, intro(_1)) }
  end

  test "one cancelled in the old app: only that app knows whether it was paid" do
    booked = lesson
    cancel(booked)
    V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: booked.id, created_at: 1.hour.from_now)
    travel_to t("2027-01-14 09:00")
    assert_no_match(/nothing was charged/, intro(booked))
  end

  test "a lesson that went ahead and was never charged says so" do
    taught = lesson(status: "completed", starts_at: t("2026-12-13 10:00"), ends_at: t("2026-12-13 11:00"))
    a_month_later
    assert_nil intro(taught)
    assert_equal "Not charged through HiCoach", paid(taught)
  end
end
