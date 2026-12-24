require "test_helper"

# Staff hear that Airwallex can't be reached (MoneyWatchJob): not at the first failure, then once, and once a day while it lasts.
class MoneyWatchJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "with Airwallex down it tries again ten minutes later, then reports it" do
    with_payments do |fake|
      assert_no_error_reported { MoneyWatchJob.perform_now }
      assert_enqueued_jobs 0

      fake.down = true
      assert_no_error_reported { MoneyWatchJob.perform_now }
      assert_enqueued_jobs 1, only: MoneyWatchJob
      report = assert_error_reported(Payments::Unavailable) { perform_enqueued_jobs }
      assert_includes report.context[:what_it_means], "Airwallex can't be reached"
      assert_enqueued_jobs 0
    end
  end

  test "six hours down is told once, a second day again, and the next time it is down at once" do
    with_payments do |fake|
      travel_to t("2026-12-14 07:21")
      fake.down = true
      told = -> { capture_error_reports(Payments::Unavailable) { perform_enqueued_jobs { MoneyWatchJob.perform_later } }.size }
      assert_equal 1, told.call
      5.times do
        travel 1.hour
        assert_equal 0, told.call
      end
      travel_to t("2026-12-15 07:21")
      assert_equal 1, told.call

      fake.down = false
      travel 1.hour
      assert_equal 0, told.call
      fake.down = true
      travel 1.hour
      assert_equal 1, told.call
    end
  end

  test "messages that are refused with none taken in since are told of within the hour, once until one was taken in again" do
    with_payments do
      travel_to t("2026-12-12 09:21")
      JobRun.finished!(MoneyWatchJob::HEARD, at: 2.hours.ago)
      JobRun.finished!(MoneyWatchJob::REFUSED, at: 10.minutes.ago)
      report = assert_error_reported(MoneyWatchJob::MessagesRefused) { MoneyWatchJob.perform_now }
      assert_includes report.context[:what_it_means], "secret"

      travel 1.hour
      JobRun.finished!(MoneyWatchJob::REFUSED, at: 10.minutes.ago)
      assert_no_error_reported { MoneyWatchJob.perform_now }

      JobRun.finished!(MoneyWatchJob::HEARD, at: 5.minutes.ago)
      assert_no_error_reported { MoneyWatchJob.perform_now }

      travel 2.hours
      assert_no_error_reported { MoneyWatchJob.perform_now }
      JobRun.finished!(MoneyWatchJob::REFUSED, at: 10.minutes.ago)
      assert_error_reported(MoneyWatchJob::MessagesRefused) { MoneyWatchJob.perform_now }
    end
  end

  test "a lesson still on with no money held 45 minutes after its deadline is told of, once" do
    travel_to t("2026-12-14 09:00")
    give_card(users(:sarah_koh))
    booked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    with_payments do
      travel_to t("2026-12-14 10:44")
      assert_no_error_reported { MoneyWatchJob.perform_now }
      travel 1.minute
      report = assert_error_reported(MoneyWatchJob::LessonNotHeld) { MoneyWatchJob.perform_now }
      assert_includes report.error.message, booked.id
      assert_no_error_reported { MoneyWatchJob.perform_now }
      assert_equal "confirmed", booked.reload.status

      # Moved into its last day: from then.
      JobRun.delete_all
      booked.update!(starts_at: t("2026-12-14 18:00"), ends_at: t("2026-12-14 19:00"))
      travel 44.minutes
      assert_no_error_reported { MoneyWatchJob.perform_now }
      travel 1.minute
      assert_error_reported(MoneyWatchJob::LessonNotHeld) { MoneyWatchJob.perform_now }
    end
  end

  test "a lesson that waits for Airwallex, or for the student's bank after it was out of reach, is told of only after the last try" do
    travel_to t("2026-12-14 09:00")
    give_card(users(:sarah_koh))
    booked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    with_payments do |fake|
      fake.down = true
      CardHoldsJob.perform_now
      fake.down = false
      travel_to t("2026-12-14 11:00")
      assert_no_error_reported { MoneyWatchJob.perform_now }
      booked.card_payments.sole.update!(status: "needs_action")
      travel_to t("2026-12-14 22:44")
      assert_no_error_reported { MoneyWatchJob.perform_now }
      travel 1.minute
      assert_error_reported(MoneyWatchJob::LessonNotHeld) { MoneyWatchJob.perform_now }
    end
  end

  test "a lesson whose earlier hold was let go, with none in its place, is told of too" do
    travel_to t("2026-12-14 12:00")
    card = give_card(users(:sarah_koh))
    booked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    CardPayment.create!(lesson: booked, payer: users(:sarah_koh), payment_card: card, amount_cents: 8000, status: "released", intent_id: "int_1",
                        held_at: t("2026-12-10 10:00"), settled_at: t("2026-12-11 10:00"))
    with_payments do
      travel 45.minutes
      report = assert_error_reported(MoneyWatchJob::LessonNotHeld) { MoneyWatchJob.perform_now }
      assert_includes report.error.message, booked.id
    end
  end

  test "a lesson with its money held, one whose hold was lost late, and one whose payer never had a card aren't told of" do
    travel_to t("2026-12-14 12:00")
    give_card(users(:sarah_koh))
    held = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-15 08:00"), ends_at: t("2026-12-15 09:00"))
    with_payments do |fake|
      payment = Payments::PlaceHold.new(held, now: t("2026-12-12 10:00")).call
      assert_no_error_reported { MoneyWatchJob.perform_now }

      fake.intent_becomes(payment.intent_id, "CANCELLED")
      Payments::Sync.new(payment, now: Time.current).call
      assert LostHold.payment_for(held.reload)
      assert_no_error_reported { MoneyWatchJob.perform_now }
    end
  end

  test "with payments off there is nothing to ask" do
    assert_no_error_reported { MoneyWatchJob.perform_now }
    assert_enqueued_jobs 0
  end
end
