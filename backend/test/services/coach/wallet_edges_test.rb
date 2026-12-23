require "test_helper"

# The edges of the coach's wallet (spec, "Payouts and earnings" and "Chargebacks"): the smallest withdrawal, a
# lesson that ends at midnight on a month's last day, a chargeback inside a lesson's 48 hours, and which
# withdrawal a chargeback comes off first. Mei's wallet is empty until a test puts money in it.
module Coach
  class WalletEdgesTest < ActiveSupport::TestCase
    setup { mei.bank_accounts.create!(recipient_id: "ben_mei", bank: "ocbc", last4: "5678") }

    def mei = coach_profiles(:mei)
    def sarah = users(:sarah_koh)
    def available(at) = Wallet.available_cents(mei, t(at))
    def withdraw(at) = Withdraw.new(mei, now: t(at)).call

    def earned(cents, at: "2026-12-11 09:00")
      CoachEarning.create!(coach_profile: mei, amount_cents: cents, source: "package_upfront", earned_at: t(at))
    end

    # Sarah's one-hour lesson with Mei, held and booked three days before it.
    def lesson(from)
      give_card(sarah) if sarah.payment_cards.none?
      starts_at = t(from)
      travel_to starts_at - 3.days
      booked = create_confirmed(learner: :sarah_koh, coach_profile: mei, starts_at: starts_at, ends_at: starts_at + 1.hour)
      Payments::PlaceHold.new(booked, now: Time.current).call
      booked
    end

    def run_charges(at)
      travel_to t(at)
      CardChargesJob.perform_now
    end

    # What the student's bank says about the lesson's payment.
    def dispute(fake, lesson, at:)
      fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                                    amount_cents: 8000, respond_by: t(at) + 5.days)
      Payments::Chargeback.new("dst_1", now: t(at)).call
    end

    test "there is no minimum and no fee: one cent can be withdrawn, whole" do
      earned(1)
      assert_equal [ 1, Date.new(2026, 12, 13) ], withdraw("2026-12-12 08:45").values_at(:amount_cents, :paid_on)
      assert_equal 0, available("2026-12-12 08:45")
    end

    test "a wallet below zero has nothing to withdraw" do
      earned(-500)
      assert_equal "nothing_to_withdraw", assert_raises(::Requests::Refused) { withdraw("2026-12-12 08:45") }.code
      assert_empty mei.withdrawals
    end

    test "a lesson that ends at midnight on the year's last day is charged once, and can be withdrawn 48 hours after that midnight" do
      with_payments do |fake|
        late = lesson("2026-12-31 23:00")
        run_charges("2026-12-31 23:59")
        assert_empty fake.captured

        run_charges("2027-01-01 00:00")
        run_charges("2027-01-01 00:05")
        assert_equal [ "completed", [ 8000 ] ], [ late.reload.status, fake.captured.map(&:last) ]
        assert_equal 7612, mei.coach_earnings.find_by!(lesson: late).amount_cents

        assert_equal [ 0, 7612 ], [ available("2027-01-02 23:59"), available("2027-01-03 00:00") ]
        # Sun 3 Jan 00:00 is past that Saturday's 11:59 pm.
        assert_equal Date.new(2027, 1, 10), withdraw("2027-01-03 00:00").paid_on
      end
    end

    # As when two runs of the job overlap and only one of them took the money.
    test "a lesson the card has paid for is never recorded as owed too" do
      with_payments do
        taught = lesson("2026-12-07 10:00")
        run_charges("2026-12-07 11:00")
        assert_nil Payments::Unpaid.record(taught.reload, nil, now: Time.current)
        assert_not UnpaidCharge.owing_by?(sarah)
      end
    end

    test "a chargeback inside the lesson's 48 hours counts at once, while the lesson's own pay still waits" do
      with_payments do |fake|
        earned(10_000)
        taught = lesson("2026-12-11 10:00")
        run_charges("2026-12-11 11:00")
        assert_equal 10_000, available("2026-12-12 08:45")

        dispute(fake, taught, at: "2026-12-12 08:45")
        assert_equal 2_000, available("2026-12-12 08:45")
        assert_equal 9_612, available("2026-12-13 11:00")
      end
    end

    test "a chargeback comes off the latest withdrawal first, and removes one it uses up" do
      with_payments do |fake|
        taught = lesson("2026-12-07 10:00")
        run_charges("2026-12-07 11:00")
        first = withdraw("2026-12-10 09:00")
        earned(5_000)
        second = withdraw("2026-12-11 10:00")
        assert_equal [ 7612, 5000 ], [ first.amount_cents, second.amount_cents ]

        dispute(fake, taught, at: "2026-12-12 08:45")
        assert_not Withdrawal.exists?(second.id)
        assert_equal [ 4612, 3000 ], first.reload.values_at(:amount_cents, :reduced_cents)
        assert_equal 0, available("2026-12-12 08:45")
      end
    end
  end
end
