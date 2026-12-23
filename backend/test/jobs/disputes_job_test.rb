require "test_helper"

# Airwallex's message that a dispute has moved on never arrived: the job asks (spec, "Chargebacks in the app").
class DisputesJobTest < ActiveSupport::TestCase
  setup do
    travel_to t("2026-12-12 08:45")
    @bank = Payments.gateway = Payments::Fake.new
    give_card(users(:sarah_koh))
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-11 10:00"), ends_at: t("2026-12-11 11:00"))
    Payments::PlaceHold.new(@lesson, now: t("2026-12-10 10:00")).call
    @payment = Payments::Charge.new(@lesson, now: t("2026-12-11 11:02")).call
    @lesson.update!(status: "completed")
    at_the_bank("dst_1", "PRE_CHARGEBACK", "REQUIRES_RESPONSE")
    @dispute = Payments::Chargeback.new("dst_1", now: Time.current).call
  end
  teardown { Payments.gateway = nil }

  # What Airwallex says about it now. HiCoach isn't told.
  def at_the_bank(id, stage, status)
    @bank.dispute_becomes(id, intent_id: @payment.intent_id, stage: stage, status: status, amount_cents: 8000)
  end

  def off_the_wallet = @dispute.reload.coach_earnings.sum(:amount_cents)

  test "money the bank took back comes off the coach's wallet without a message, once, and goes back when the dispute is won" do
    DisputesJob.perform_now
    assert_equal 0, off_the_wallet

    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    2.times { DisputesJob.perform_now }
    assert_equal [ "CHARGEBACK", -8000 ], [ @dispute.reload.stage, off_the_wallet ]
    assert_equal 1, Notification.where(user: @lesson.coach_profile.user, kind: "lesson_charge_disputed").count

    at_the_bank("dst_1", "CHARGEBACK", "WON")
    2.times { DisputesJob.perform_now }
    assert_equal [ "WON", 0 ], [ @dispute.reload.status, off_the_wallet ]
  end

  test "one that was won and is reopened without a message is found the next night, for 90 days" do
    at_the_bank("dst_1", "CHARGEBACK", "WON")
    DisputesJob.perform_now
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    DisputesJob.perform_now
    assert_equal [ "WON", 0 ], [ @dispute.reload.status, off_the_wallet ]

    travel_to t("2027-03-14 04:39")
    DisputesJob.perform_now
    assert_equal "WON", @dispute.reload.status

    travel_to t("2027-03-12 04:39")
    2.times { DisputesJob.perform_now }
    assert_equal [ "REQUIRES_RESPONSE", -8000 ], [ @dispute.reload.status, off_the_wallet ]
  end

  test "a dispute whose first message was lost is found within the hour, once" do
    CardDispute.delete_all
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    2.times { DisputesJob.perform_now }
    @dispute = CardDispute.sole
    assert_equal [ "dst_1", @payment, "CHARGEBACK", -8000 ], [ @dispute.airwallex_id, @dispute.card_payment, @dispute.stage, off_the_wallet ]
    assert_equal 1, Notification.where(user: @lesson.coach_profile.user, kind: "lesson_charge_disputed").count
  end

  test "one lost before HiCoach ever heard of it comes off the wallet too, and one of a payment that isn't HiCoach's is left alone" do
    CardDispute.delete_all
    at_the_bank("dst_1", "CHARGEBACK", "LOST")
    @bank.dispute_becomes("dst_2", intent_id: "int_elsewhere", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 500)
    DisputesJob.perform_now
    @dispute = CardDispute.sole
    assert_equal [ "LOST", -8000 ], [ @dispute.status, off_the_wallet ]
  end

  test "it reads the last 3 days of the list every hour, and the last 90 after 4 am; without the list the known ones are still asked" do
    asked = []
    @bank.define_singleton_method(:disputes_changed_since) { |time| asked << time and raise Payments::Unavailable, "no list" }
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    DisputesJob.perform_now
    assert_equal(-8000, off_the_wallet)
    travel_to t("2026-12-13 04:39")
    DisputesJob.perform_now
    assert_equal [ t("2026-12-09 08:45"), t("2026-09-14 04:39") ], asked
  end

  test "an answer that can't be read is reported, and the disputes after it are still asked about" do
    CardDispute.create!(airwallex_id: "dst_0", card_payment: @payment, stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 100,
                        opened_at: 1.day.ago)
    at_the_bank("dst_0", "", "")
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    CardDispute.stub(:still_open, CardDispute.order(:airwallex_id)) do
      assert_error_reported(ActiveRecord::RecordInvalid) { DisputesJob.perform_now }
    end
    assert_equal(-8000, off_the_wallet)
  end

  test "one Airwallex doesn't answer for is left for the next run, and with payments off nothing is asked" do
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    @bank.down = true
    DisputesJob.perform_now
    assert_equal "PRE_CHARGEBACK", @dispute.reload.stage

    @bank.down = false
    Payments.gateway = nil
    DisputesJob.perform_now
    assert_equal "PRE_CHARGEBACK", @dispute.reload.stage
  end
end
