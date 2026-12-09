require "test_helper"
require_relative "admin_test_helper"

# The Sunday payouts in the admin panel (spec, "Payouts and earnings", 9 Dec 2026). Daniel has
# S$1,409.72 to withdraw on Sat 12 Dec and a DBS account ending 4321; Sunday is 13 Dec.
class AdminPayoutsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include ActiveJob::TestHelper

  SATURDAY = "2026-12-12 08:45".freeze
  SUNDAY = "2026-12-13 10:00".freeze

  def daniel = coach_profiles(:daniel)
  def mei = coach_profiles(:mei)
  def asked(coach = daniel, at: SATURDAY) = Coach::Withdraw.new(coach, now: t(at)).call
  def wallet(coach = daniel) = Coach::Wallet.new(coach, now: Time.current).call

  # Mei has S$50 in her wallet.
  def mei_earns
    CoachEarning.create!(coach_profile: mei, amount_cents: 5000, source: "package_upfront", earned_at: t("2026-12-11 09:00"))
  end

  def mei_asks
    mei.bank_accounts.create!(recipient_id: "ben_mei", bank: "ocbc", last4: "5678")
    mei_earns
    asked(mei)
  end

  def page
    get admin_payouts_path
    assert_response :ok
    response.body
  end

  # Does it, then returns the page it lands back on.
  def back_on_the_page
    assert_redirected_to admin_payouts_path
    follow_redirect!
    response.body
  end

  def approve(count:, total_cents:)
    post approve_admin_payouts_path, params: { count: count, total_cents: total_cents }
    back_on_the_page
  end

  test "signed out, the page asks to sign in and nothing can be approved" do
    get admin_payouts_path
    assert_redirected_to admin_sign_in_path
    post approve_admin_payouts_path, params: { count: 1, total_cents: 140_972 }
    assert_redirected_to admin_sign_in_path
  end

  test "approving the list sends each payout through Airwallex, and the coach is paid" do
    with_payments do |fake|
      withdrawal = asked
      staff = sign_in_approver
      travel_to t(SUNDAY) do
        body = page
        [ "Payouts (1)", "Airwallex has <strong>S$100,000</strong> available", "<strong>S$1,409.72</strong> for 1 payout",
          "Daniel Reyes", "DBS / POSB account ending 4321", "Ready", "Approve and send S$1,409.72 in 1 payout" ].each do |text|
          assert_includes body, text
        end

        assert_enqueued_with(job: SendPayoutJob) do
          assert_includes approve(count: 1, total_cents: 140_972), "Approved. 1 payout is being sent: S$1,409.72 in all."
        end
        payout = withdrawal.payouts.sole
        assert_equal [ "starting", staff.id, 140_972, "ben_fixture_daniel", "dbs", "4321" ],
                     [ payout.status, payout.staff_id, payout.amount_cents, payout.recipient_id, payout.bank, payout.last4 ]
        assert_equal "sending", withdrawal.reload.status

        perform_enqueued_jobs
        assert_equal({ recipient_id: "ben_fixture_daniel", amount_cents: 140_972, request_id: payout.request_id,
                       reference: "HiCoach payout", state: "SCHEDULED", failure_reason: nil }, fake.payouts.values.sole)
        assert_equal [ "sent", fake.payouts.keys.sole, "SCHEDULED" ], payout.reload.values_at(:status, :airwallex_id, :airwallex_status)
        body = page
        [ ">Payouts</a>", "Nothing to send.", "With Airwallex", "Being sent", payout.airwallex_id, "Sam Staff" ].each do |text|
          assert_includes body, text
        end
        assert_not_includes body, "Approve and send"
        shown = wallet
        assert_equal "On its way to your bank", shown[:withdrawals].first[:line]
        assert_equal "S$1,409.72 is on its way to your bank.", shown.dig(:on_the_way, :line)

        # Airwallex pays it, and is asked.
        fake.payout_becomes(payout.airwallex_id, "PAID")
        post check_admin_payouts_path
        assert_includes back_on_the_page, "Checked with Airwallex."
        assert_equal [ "paid", Date.new(2026, 12, 13) ], withdrawal.reload.values_at(:status, :paid_on)
        assert_equal [ "paid", t(SUNDAY) ], payout.reload.values_at(:status, :paid_at)
        assert_equal({ "amount_cents" => 140_972, "bank_account" => "DBS / POSB account ending 4321" },
                     Notification.where(user: daniel.user, kind: "payout_paid").sole.data)
        assert_includes response.body, "Paid Sun 13 Dec 2026, 10:00 am"
        shown = wallet
        assert_equal [ "Paid on Sun 13 Dec", nil, 0 ], [ shown[:withdrawals].first[:line], shown[:on_the_way], shown[:available_cents] ]
        assert_equal 10_000_000 - 140_972, fake.balance
      end
    end
  end

  test "a list that changed since the page was opened isn't sent, and nothing is sent twice" do
    with_payments do |fake|
      asked
      sign_in_approver
      travel_to t(SUNDAY) do
        assert_includes approve(count: 1, total_cents: 100), "The list changed while you were looking at it."
        assert_includes approve(count: 2, total_cents: 140_972), "The list changed while you were looking at it."
        assert_equal 0, Payout.count
        assert_no_enqueued_jobs

        approve(count: 1, total_cents: 140_972)
        assert_includes approve(count: 1, total_cents: 140_972), "There is nothing to send."
        perform_enqueued_jobs
        assert_equal 1, fake.payouts.size
      end
    end
  end

  test "a payout held back with a reason stays off the list until it is released" do
    with_payments do |fake|
      daniels = asked
      meis = mei_asks
      staff = sign_in_approver
      travel_to t(SUNDAY) do
        post hold_admin_payout_path(daniels)
        assert_includes back_on_the_page, "Type why this payout is held back."
        post hold_admin_payout_path(daniels), params: { reason: "a" * 501 }
        assert_includes back_on_the_page, "Keep the reason to 500 characters."
        assert_not daniels.reload.held?

        post hold_admin_payout_path(daniels), params: { reason: "  Checking a complaint  first " }
        body = back_on_the_page
        [ "Daniel Reyes&#39;s S$1,409.72 is held back.", "On hold", "Checking a complaint first", "Release",
          "Approve and send S$50 in 1 payout" ].each { assert_includes body, _1 }
        assert_equal [ staff.id, "Checking a complaint first", t(SUNDAY) ], daniels.reload.values_at(:held_by_id, :held_reason, :held_at)
        assert_equal "On hold while HiCoach checks it", wallet[:withdrawals].first[:line]

        approve(count: 1, total_cents: 5000)
        perform_enqueued_jobs
        assert_equal %w[requested sending], [ daniels.reload.status, meis.reload.status ]
        assert_equal [ "ben_mei" ], fake.payouts.values.pluck(:recipient_id)

        # One already with Airwallex can't be held any more.
        post hold_admin_payout_path(meis), params: { reason: "Too late" }
        assert_includes back_on_the_page, "That payout is already with Airwallex, or paid."

        delete hold_admin_payout_path(daniels)
        body = back_on_the_page
        assert_includes body, "Daniel Reyes&#39;s S$1,409.72 is back on the list."
        assert_includes body, "Approve and send S$1,409.72 in 1 payout"
        assert_equal [ nil, nil, nil ], daniels.reload.values_at(:held_by_id, :held_reason, :held_at)
      end
    end
  end

  test "a payout that fails stays out of the wallet and is sent again, to the coach's new bank account" do
    with_payments do |fake|
      withdrawal = asked
      sign_in_approver
      first = nil
      travel_to t(SUNDAY) do
        approve(count: 1, total_cents: 140_972)
        perform_enqueued_jobs
        first = withdrawal.payouts.sole
        fake.payout_becomes(first.airwallex_id, "FAILED", failure_reason: "90101: Invalid account name/number")
        Payouts::Sync.new(first, now: Time.current).call

        assert_equal "failed", withdrawal.reload.status
        assert_equal [ "failed", "90101: Invalid account name/number", t(SUNDAY) ], first.reload.values_at(:status, :failure_reason, :failed_at)
        assert Notification.exists?(user: daniel.user, kind: "payout_failed")
        shown = wallet
        assert_equal 0, shown[:available_cents]
        assert_equal "Couldn't be paid: check your bank account, and HiCoach will send it again", shown[:withdrawals].first[:line]
        assert_equal [ 140_972, "S$1,409.72 is waiting to be paid." ], shown[:on_the_way].values_at(:amount_cents, :line)

        body = page
        [ "Payouts (1)", "Failed", "90101: Invalid account name/number", "to the DBS / POSB account ending 4321",
          "Send again now", "Approve and send S$1,409.72 in 1 payout" ].each { assert_includes body, _1 }
      end

      # The coach puts their bank account right, and staff send it again.
      travel_to t("2026-12-13 11:00") do
        put "/api/v1/coach/bank_account", params: { bank: "uob", account_number: "1234567890", account_name: "Daniel Reyes" },
                                          headers: auth(:daniel), as: :json
        assert_response :ok
        post send_again_admin_payout_path(withdrawal)
        assert_includes back_on_the_page, "Daniel Reyes&#39;s S$1,409.72 is being sent again."
        perform_enqueued_jobs

        second = withdrawal.payouts.order(:created_at).last
        assert_equal [ "sent", "uob", "7890", 140_972 ], second.values_at(:status, :bank, :last4, :amount_cents)
        assert_not_equal first.request_id, second.request_id
        assert_equal daniel.bank_accounts.current.sole.recipient_id, fake.payouts.fetch(second.airwallex_id)[:recipient_id]
        assert_equal "sending", withdrawal.reload.status

        # A late word about the old transfer doesn't undo the new one.
        Payouts::Sync.new(first, now: Time.current).call
        assert_equal "sending", withdrawal.reload.status

        fake.payout_becomes(second.airwallex_id, "PAID")
        Payouts::Sync.new(second, now: Time.current).call
        assert_equal "paid", withdrawal.reload.status
        assert_equal %w[failed paid], withdrawal.payouts.order(:created_at).pluck(:status)
      end
    end
  end

  test "the list can't be approved when Airwallex's balance doesn't cover it, and a thin balance is flagged" do
    with_payments do |fake|
      withdrawal = asked
      sign_in_approver
      travel_to t(SUNDAY) do
        fake.balance = 100_000
        body = page
        assert_includes body, "The balance doesn't cover the list"
        assert_not_includes body, "Approve and send"
        assert_includes approve(count: 1, total_cents: 140_972),
                        "Airwallex has S$1,000 and this comes to S$1,409.72. Nothing was sent"
        assert_empty fake.payouts
        assert_equal "requested", withdrawal.reload.status
        assert_no_enqueued_jobs

        fake.balance = 140_972 + 20_000
        body = page
        assert_includes body, "leaves S$200 in Airwallex, less than the"
        assert_includes body, "Approve and send S$1,409.72 in 1 payout"

        fake.down = true
        assert_includes page, "Airwallex couldn't be reached for the balance."
        assert_includes approve(count: 1, total_cents: 140_972), "Airwallex couldn&#39;t be reached to check the balance."
        assert_equal 0, Payout.count
      end
    end
  end

  test "a withdrawal for a later Sunday, or from a coach with no bank account, isn't on the list to send" do
    mei_earns
    asked(mei)
    asked(daniel, at: "2026-12-13 09:00")
    sign_in_approver
    travel_to t(SUNDAY) do
      body = page
      [ "Payouts (1)", "Payouts can't be sent here: this site has no Airwallex keys.", "Mei Tan", "None yet",
        "Waiting for the coach to add a bank account", "For a later Sunday", "Sun 20 Dec" ].each { assert_includes body, _1 }
      assert_not_includes body, "Approve and send"
      assert_includes approve(count: 1, total_cents: 5000), "this site has no Airwallex keys"
      post check_admin_payouts_path
      assert_includes back_on_the_page, "this site has no Airwallex keys"

      with_payments do |fake|
        body = page
        assert_includes body, "<strong>S$0</strong> for 0 payouts"
        assert_not_includes body, "Approve and send"
        assert_includes approve(count: 0, total_cents: 0), "There is nothing to send."
        assert_empty fake.payouts
      end
    end
  end

  test "staff who aren't named to approve payouts see the list and can hold back, but can't send" do
    with_payments do |fake|
      withdrawal = asked
      sign_in_staff
      travel_to t(SUNDAY) do
        body = page
        [ "Payouts (1)", "Daniel Reyes", "Ready", "Only staff named to approve payouts can send this list.", "Hold back" ].each do |text|
          assert_includes body, text
        end
        assert_not_includes body, "Approve and send"
        assert_includes approve(count: 1, total_cents: 140_972), "Only staff named to approve payouts can send them."
        assert_equal [ 0, "requested" ], [ Payout.count, withdrawal.reload.status ]
        assert_no_enqueued_jobs

        post hold_admin_payout_path(withdrawal), params: { reason: "Checking a complaint" }
        assert_includes back_on_the_page, "is held back."
        delete hold_admin_payout_path(withdrawal)
        assert_includes back_on_the_page, "is back on the list."

        # A failed payout can't be sent again by them either.
        withdrawal.update!(status: "failed")
        assert_not_includes page, "Send again now"
        post send_again_admin_payout_path(withdrawal)
        assert_includes back_on_the_page, "Only staff named to approve payouts can send them."
        assert_empty fake.payouts
      end

      # Named by someone who approves payouts, they can.
      StaffMember.active.find_by!(email: "sam@hicoach.app").update!(approves_payouts: true)
      travel_to t(SUNDAY) do
        assert_includes page, "Send again now"
        assert_includes approve(count: 1, total_cents: 140_972), "Approved. 1 payout is being sent"
      end
    end
  end

  test "the coach's page says where their payouts go" do
    sign_in_staff
    get admin_coach_path(daniel)
    assert_includes response.body, "Payouts go to: DBS / POSB account ending 4321"
    get admin_coach_path(mei)
    assert_includes response.body, "Payouts go to: no bank account yet"
  end
end
