require "test_helper"

# Cards that don't transfer (spec): Sarah was moved from the old app with no card. Her lesson is on
# Tue 15 Dec at 10 am, so its hold is due from Wed 9 Dec and its deadline is Mon 14 Dec at 10 am.
class PaymentsCardGraceTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  def now = t("2026-12-12 08:45")
  def sarah = users(:sarah_koh)
  def booked = @booked ||= create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))

  def moved(at: now) = V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: sarah.id, created_at: at)

  def run_at(time) = travel_to(time) { CardHoldsJob.perform_now }
  def reminders = Notification.where(lesson: booked, kind: "lesson_card_missing").order(:created_at)
  def card_missing?(at) = Coach::LessonDetails.new(booked.coach_profile, booked.reload, now: at).call[:lesson][:card_missing]

  test "told at once, then each later day at 10 am, until the deadline cancels the lesson" do
    moved
    booked
    with_payments do
      run_at(now)
      assert_equal [ now ], reminders.pluck(:created_at)
      run_at(t("2026-12-12 10:05"))
      run_at(t("2026-12-13 09:55"))
      assert_equal 1, reminders.count

      run_at(t("2026-12-13 10:00"))
      run_at(t("2026-12-13 10:05"))
      assert_equal [ now, t("2026-12-13 10:00") ], reminders.pluck(:created_at)

      run_at(t("2026-12-14 10:00"))
    end
    assert_equal 2, reminders.count
    assert_equal "failed_hold", booked.reload.cancellation.reason
    told = Notification.where(lesson: booked, kind: "lesson_hold_failed").index_by(&:user)
    assert_equal "You have no card saved, so your lesson with Daniel on Tue 15 Dec, 10:00 am is cancelled. Nothing was charged. " \
                 "Add a card, then book again.", told[sarah].body
    assert_equal "Sarah has no card saved, so the lesson with Sarah Koh on Tue 15 Dec, 10:00 am is cancelled. Nothing was charged.",
                 told[users(:daniel)].body
  end

  test "the notice says what to do and by when, on the phone and by email, even with a phone the push reaches" do
    moved
    booked
    give_phone(sarah)
    with_payments do
      with_push do |fake|
        run_at(now)
        notice = reminders.sole
        assert notice.emailed_at
        assert_enqueued_emails 1
        travel_to(now) { perform_enqueued_jobs(only: PushJob) }
        assert_equal 1, fake.sent.size
        assert_equal "Add your card to keep your lesson on Tue 15 Dec", notice.reload.title
        assert_equal "Your card didn't move over from the old HiCoach app, so the payment for your lesson with Daniel " \
                     "on Tue 15 Dec, 10:00 am can't be held yet. Add your card by Mon 14 Dec, 10:00 am, or the lesson is cancelled.",
                     notice.body
      end
    end
  end

  test "a card added stops the reminders and the coach's flag, and the hold is placed" do
    moved
    booked
    with_payments do
      run_at(now)
      assert card_missing?(now)

      give_card(sarah)
      run_at(t("2026-12-12 09:00"))
      run_at(t("2026-12-13 10:00"))
    end
    assert_equal 1, reminders.count
    assert_equal "held", CardPayment.find_by!(lesson: booked).status
    assert_not card_missing?(t("2026-12-13 10:00"))
  end

  test "the coach's lists flag the lesson too" do
    moved
    booked
    with_payments { run_at(now) }
    cards = Coach::LessonCard.for_list([ booked.reload ], now: now)
    assert_equal [ true ], cards.map { _1[:card_missing] }
  end

  test "after the 2 weeks a lesson not yet reminded gets none, and one already reminded keeps getting them" do
    moved(at: now - 14.days)
    booked
    with_payments { run_at(now) }
    assert_empty reminders
    assert_not card_missing?(now)

    Notification.create!(user: sarah, lesson: booked, kind: "lesson_card_missing", channel: "in_app", created_at: now - 1.day)
    with_payments { run_at(t("2026-12-12 10:00")) }
    assert_equal 2, reminders.count
  end

  test "a payer who wasn't moved, or has a card, is not reminded" do
    booked
    with_payments { run_at(now) }
    assert_empty reminders

    moved
    give_card(sarah)
    with_payments { run_at(now) }
    assert_empty reminders
    assert_equal "held", booked.card_payments.sole.status
  end
end
