require "test_helper"

# What is left in a removed coach's wallet (spec, "Small choices Joshua left to Claude", 18). Staff remove
# Daniel on Sat 12 Dec 2026, 8:45 am, with S$1,399.56 available and S$76.12 more from 14 Dec: the 14 days end on
# Sat 26 Dec, and Sunday is the 27th.
module Coach
  class RemovedPayoutTest < ActiveJob::TestCase
    def daniel = coach_profiles(:daniel)
    def nina = users(:nina)
    # Daniel has one more, paid on 6 Dec.
    def asked_for = daniel.withdrawals.unpaid
    def now = t("2026-12-12 08:45")
    def run_at(time) = travel_to(t(time)) { PackageCreditsJob.perform_now }
    def ready(time) = Payouts::List.new(now: t(time)).then { |list| list.ready.map { _1.withdrawal.amount_cents } }
    def waits(time) = Payouts::List.new(now: t(time)).due.map { [ _1.problem, _1.waits_for ] }
    def approve(time) = travel_to(t(time)) { Payouts::Approve.new(staff: nina, now: Time.current).call }

    setup do
      @fake = Payments::Fake.new
      Payments.gateway = @fake
      StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
    end
    teardown { Payments.gateway = nil }

    def remove = travel_to(now) { Admin::CoachRemovals.remove(daniel, reason: "Stopped answering", by: nina, now: now) }

    test "nothing is asked for in the 14 days; then the whole wallet is, once, for the next Sunday" do
      remove
      run_at "2026-12-26 08:40"
      assert_empty asked_for

      left = Wallet.available_cents(daniel, t("2026-12-26 08:45"))
      assert_operator left, :>, 0
      2.times { run_at "2026-12-26 08:45" }
      assert_equal [ [ left, Date.new(2026, 12, 27), "requested" ] ], asked_for.pluck(:amount_cents, :paid_on, :status)
      assert_equal [ left ], ready("2026-12-27 10:00")
      assert_equal [ left ], approve("2026-12-27 10:00").map(&:amount_cents)
    end

    test "a payout asked for before the removal waits the 14 days too" do
      asked = travel_to(now) { Withdraw.new(daniel, now: now).call }
      remove
      assert_equal [ [ "Waits", "Waits until 26 Dec 2026, 14 days after the removal" ] ], waits("2026-12-13 10:00")
      assert_raises(Admin::Refused) { approve("2026-12-13 10:00") }
      assert_equal "requested", asked.reload.status
      assert_includes ready("2026-12-27 10:00"), asked.amount_cents
    end

    test "a list made just before the removal doesn't send the payout" do
      asked = travel_to(now) { Withdraw.new(daniel, now: now).call }
      list = Payouts::List.new(now: t("2026-12-13 10:00"))
      list.ready
      remove
      Payouts::List.stub(:new, list) { assert_empty approve("2026-12-13 10:00") }
      assert_equal "requested", asked.reload.status
    end

    test "a disagreement HiCoach hasn't decided holds it, and deciding lets it go" do
      remove
      open = Disagreement.create!(lesson: lessons(:priya_done), opened_by: users(:priya), side: "student", opened_at: now, reason: "Short")
      run_at "2026-12-26 09:00"
      assert_empty asked_for
      assert_equal "Waits until a student's dispute is settled", RemovedPayout.new(daniel.reload, now: t("2026-12-26 09:00")).waits_for

      open.update!(decided_at: t("2026-12-28 10:00"), decided_by: nina, outcome: "unchanged", decision: "It was a full hour")
      run_at "2026-12-28 11:00"
      assert_equal [ Date.new(2027, 1, 3) ], asked_for.pluck(:paid_on)
    end

    test "a dispute with a student's bank holds it until it is over, also one opened after the payout was asked for; another coach's doesn't" do
      remove
      run_at "2026-12-26 09:00"
      assert_equal 1, ready("2026-12-27 10:00").size
      disputed = ->(lesson, id) do
        payment = CardPayment.create!(lesson: lesson, payer: users(:priya), payment_card: @card ||= give_card(users(:priya)), status: "charged", amount_cents: 8000, charged_cents: 8000,
                                      intent_id: "int_#{id}")
        CardDispute.create!(card_payment: payment, airwallex_id: id, stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 8000, opened_at: now)
      end
      disputed.(lessons(:mei_nina_completed), "dst_mei")
      assert_equal 1, ready("2026-12-27 10:00").size

      dispute = disputed.(lessons(:priya_done), "dst_daniel")
      assert_equal [ [ "Waits", "Waits until a student's dispute is settled" ] ], waits("2026-12-27 10:00")
      dispute.update!(status: "WON")
      assert_equal 1, ready("2026-12-27 10:00").size
    end

    test "a coach switched on again is paid as any coach is: nothing is asked for them, and nothing waits" do
      asked = travel_to(now) { Withdraw.new(daniel, now: now).call }
      remove
      travel_to(now + 1.day) { Admin::AccountSwitches.on(daniel.user.reload, by: nina, now: Time.current) }
      run_at "2026-12-26 09:00"
      assert_equal [ asked ], asked_for.to_a
      assert_equal [ asked.amount_cents ], ready("2026-12-13 10:00")
    end

    test "with no bank account nothing is asked for, and staff read why once the 14 days are over" do
      daniel.bank_accounts.destroy_all
      remove
      assert_empty RemovedPayout.for_staff(now: t("2026-12-20 09:00"))
      run_at "2026-12-26 09:00"
      assert_empty asked_for
      row = RemovedPayout.for_staff(now: t("2026-12-26 09:00")).sole
      assert_equal [ daniel, Wallet.available_cents(daniel, t("2026-12-26 09:00")) ], [ row.coach, row.cents ]
      assert_match(/no bank account to pay it to/, row.line)
    end
  end
end
