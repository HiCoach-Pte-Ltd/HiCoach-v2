require "test_helper"

# What is left in a removed coach's wallet (spec, "Small choices Joshua left to Claude", 18). Staff remove
# Daniel on Sat 12 Dec 2026, 8:45 am, with S$1,399.56 available and S$76.12 more from 14 Dec: the 14 days end on
# Sat 26 Dec, and Sunday is the 27th.
module Coach
  class RemovedPayoutTest < ActiveJob::TestCase
    include IdsChecked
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
      Payouts::List.stub(:new, list) { assert_raises(Admin::Refused) { approve("2026-12-13 10:00") } }
      assert_empty asked.payouts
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

    { "" => false, ", also from a payout asked for before the removal" => true }.each do |also, asked_before|
      test "a bank's enquiry that may never end holds back only the disputed S$80, until staff end it#{also}" do
        travel_to(now) { Withdraw.new(daniel, now: now).call } if asked_before
        remove
        all = Wallet.available_cents(daniel, t("2026-12-26 09:00")) + asked_for.sum(:amount_cents)
        payment = CardPayment.create!(lesson: lessons(:priya_done), payer: users(:priya), payment_card: give_card(users(:priya)), status: "charged",
                                      amount_cents: 8000, charged_cents: 8000, intent_id: "int_1")
        enquiry = CardDispute.create!(card_payment: payment, airwallex_id: "dst_1", stage: "RFI", status: "EXPIRED", amount_cents: 8000, opened_at: now)
        2.times { run_at "2026-12-26 09:00" }
        assert_equal [ all - 8000 ], ready("2026-12-27 10:00")
        assert_equal [ all - 8000 ], approve("2026-12-27 10:00").map(&:amount_cents)

        # Staff ended it by hand.
        enquiry.update!(ended_as: "RFI EXPIRED")
        run_at "2026-12-28 09:00"
        assert_equal 8000, asked_for.where(status: "requested").sole.amount_cents
      end
    end

    test "with less than the disputed sum in the wallet, nothing is paid while the enquiry has no end" do
      remove
      payment = CardPayment.create!(lesson: lessons(:priya_done), payer: users(:priya), payment_card: give_card(users(:priya)), status: "charged",
                                    amount_cents: 900_000, charged_cents: 900_000, intent_id: "int_1")
      CardDispute.create!(card_payment: payment, airwallex_id: "dst_1", stage: "RFI", status: "CHALLENGED", amount_cents: 900_000, opened_at: now)
      run_at "2026-12-26 09:00"
      assert_empty asked_for
      assert_equal "Waits: S$9,000 stays in the wallet until a bank's enquiry is over (see Disputes)", RemovedPayout.new(daniel.reload, now: t("2026-12-26 09:00")).waits_for
    end

    test "the Payouts page asks nothing more for each dispute with another coach's student" do
      remove
      run_at "2026-12-26 09:00"
      card = give_card(users(:priya))
      queries = lambda do
        count = 0
        ActiveSupport::Notifications.subscribed(->(*) { count += 1 }, "sql.active_record") { waits("2026-12-27 10:00") }
        count
      end
      queries.call # the first one in a process also reads what the tables look like
      before = queries.call
      3.times do |i|
        payment = CardPayment.create!(lesson: lessons(:mei_nina_completed), payer: users(:priya), payment_card: card, status: "charged", amount_cents: 8000,
                                      charged_cents: 8000, intent_id: "int_many_#{i}")
        CardDispute.create!(card_payment: payment, airwallex_id: "dst_many_#{i}", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 8000, opened_at: now)
      end
      assert_equal before, queries.call
      assert_equal 1, ready("2026-12-27 10:00").size
    end

    # A package of S$955 paid upfront: S$915.12 of it is in Daniel's wallet, for 10 hours Sarah hasn't used.
    def sarah_buys_upfront
      travel_to(t("2026-12-01 10:00")) do
        package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "upfront")
        run = ::Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), users(:sarah_koh), now: Time.current)
        intent_id = run.start[:intent_id]
        @fake.approve(intent_id)
        run.finish(intent_id)
      end
      PackagePurchase.paid.find_by!(payer: users(:sarah_koh), price_cents: 95_500)
    end

    test "a payout approved before the removal that Airwallex never got isn't sent: the student's part comes off it and it waits" do
      sarah_buys_upfront
      asked = travel_to(now) { Withdraw.new(daniel, now: now).call }
      before = asked.amount_cents
      payout = travel_to(t("2026-12-13 10:00")) { Payouts::Approve.new(staff: nina, now: Time.current).call.sole }
      @fake.down = true
      travel_to(t("2026-12-13 10:00")) { SendPayoutJob.perform_now(payout.id) }
      @fake.down = false
      travel_to(t("2026-12-13 11:00")) { Admin::CoachRemovals.remove(daniel, reason: "Left", by: nina, now: Time.current) }

      travel_to(t("2026-12-13 11:05")) { PayoutsJob.perform_now }
      assert_empty @fake.payouts
      assert_equal [ "failed", "HiCoach removed the coach before this was sent" ], payout.reload.values_at(:status, :failure_reason)
      assert_equal [ "requested", before - 91_512 ], asked.reload.values_at(:status, :amount_cents)
      assert_equal 0, Wallet.available_cents(daniel, t("2026-12-13 11:05"))
      assert_empty Notification.where(user: daniel.user, kind: "payout_failed")

      assert_equal [ [ "Waits", "Waits until 27 Dec 2026, 14 days after the removal" ] ], waits("2026-12-20 10:00")
      assert_includes ready("2027-01-03 10:00"), before - 91_512
    end

    test "one Airwallex already has is not stopped, also when its answer was lost" do
      travel_to(now) { Withdraw.new(daniel, now: now).call }
      payout = travel_to(t("2026-12-13 10:00")) { Payouts::Approve.new(staff: nina, now: Time.current).call.sole }
      @fake.lose_answer = true
      travel_to(t("2026-12-13 10:00")) { SendPayoutJob.perform_now(payout.id) }
      @fake.lose_answer = false
      travel_to(t("2026-12-13 11:00")) { Admin::CoachRemovals.remove(daniel, reason: "Left", by: nina, now: Time.current) }
      travel_to(t("2026-12-13 11:05")) { PayoutsJob.perform_now }
      assert_equal "sent", payout.reload.status
    end

    test "while a student's credit couldn't be paid back the wallet waits, also for a payout asked for before" do
      sarah_buys_upfront
      asked = travel_to(now) { Withdraw.new(daniel, now: now).call }
      ::Packages::PayBack.stub(:call, []) do
        remove
        run_at "2026-12-26 09:00"
        assert_equal [ [ "Waits", "Waits until a student's unused credit is paid back" ] ], waits("2026-12-27 10:00")
        assert_equal [ asked ], asked_for.to_a
      end
      travel_to(t("2026-12-27 10:01")) { ::Packages::PayBack.sweep(now: Time.current) }
      assert_includes ready("2026-12-27 10:02"), asked.reload.amount_cents
      assert_equal 0, Wallet.available_cents(daniel, t("2026-12-27 10:02"))
    end

    test "a dispute of a package's payment holds it too" do
      purchase = sarah_buys_upfront
      remove
      run_at "2026-12-26 09:00"
      dispute = CardDispute.create!(package_purchase: purchase, airwallex_id: "dst_package", stage: "RFI", status: "REQUIRES_RESPONSE",
                                    amount_cents: 95_500, opened_at: now)
      assert_equal [ [ "Waits", "Waits until a student's dispute is settled" ] ], waits("2026-12-27 10:00")
      dispute.update!(status: "WON")
      assert_equal 1, ready("2026-12-27 10:00").size
    end

    test "a coach who closed their own account is paid on the next Sunday, also when staff remove them later" do
      asked = travel_to(now) { Withdraw.new(daniel, now: now).call }
      daniel.user.update_columns(closed_at: now)
      daniel.update_columns(removed_at: now + 1.hour)
      assert_equal [ asked.amount_cents ], ready("2026-12-13 10:00")
      assert_empty RemovedPayout.removed
    end

    test "one coach's failure is reported and the next is still asked for" do
      remove
      travel_to(now) { Admin::CoachRemovals.remove(coach_profiles(:mei), reason: "Left", by: nina, now: now) }
      first = RemovedPayout.removed.order(:id).first
      real = RemovedPayout.method(:new)
      broken = ->(coach, now:) { coach.id == first.id ? raise("no answer") : real.call(coach, now: now) }
      asked = 0
      RemovedPayout.stub(:new, ->(coach, now:) { broken.call(coach, now: now).tap { asked += 1 } }) do
        assert_error_reported(RuntimeError) { RemovedPayout.sweep(now: t("2026-12-26 09:00")) }
      end
      assert_equal 1, asked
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
