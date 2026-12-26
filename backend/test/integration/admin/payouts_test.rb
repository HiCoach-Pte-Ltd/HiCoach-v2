require "test_helper"
require_relative "admin_test_helper"

# The Sunday payouts in the admin panel (spec, "Payouts and earnings", 9 Dec 2026). Daniel has
# S$1,399.56 to withdraw on Sat 12 Dec and a DBS account ending 4321; Sunday is 13 Dec.
class AdminPayoutsTest < ActionDispatch::IntegrationTest
  include IdsChecked
  include AdminTestHelper
  include ActiveJob::TestHelper

  SATURDAY = "2026-12-12 08:45".freeze
  SUNDAY = "2026-12-13 10:00".freeze

  def daniel = coach_profiles(:daniel)
  def mei = coach_profiles(:mei)
  def asked(coach = daniel, at: SATURDAY) = Coach::Withdraw.new(coach, now: t(at)).call
  def wallet(coach = daniel) = Coach::Wallet.new(coach, now: Time.current).call

  def home_failed_line = Coach::HomeSummary.new(daniel, now: Time.current).call.dig(:money, :failed_line)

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

  test "a withdrawal with two payouts that are both out is on the page for every staff member, until one comes back" do
    withdrawal = asked
    sign_in_staff
    sent = { recipient_id: "ben_daniel", bank: "dbs", last4: "4321", staff: User.find_by!(email: "sam@hicoach.app") }
    first = withdrawal.payouts.create!(**sent, amount_cents: 139_956, request_id: "one", status: "failed", created_at: t(SUNDAY))
    second = withdrawal.payouts.create!(**sent, amount_cents: 131_956, request_id: "two", status: "sent", created_at: t("2026-12-13 11:30"))
    assert_no_match "Sent more than once", page

    first.update!(status: "paid")
    withdrawal.update!(status: "sending")
    page
    assert_select ".admin-nav a", "Payouts (1)"
    assert_select "#sent-twice", text: /Nothing is off the wallet yet/ do
      assert_select "li", 1
      assert_select "li", text: /Daniel Reyes:\s+S\$1,399\.56 approved Sun 13 Dec 2026, 10:00 am \(paid\) and S\$1,319\.56 approved Sun 13 Dec 2026, 11:30 am \(being sent\)/
      assert_select "button", 0
    end

    post dealt_with_admin_payout_path(withdrawal)
    assert_equal "Both payouts haven't arrived yet, so there is nothing to deal with.", flash[:alert]

    second.update!(status: "failed")
    assert_no_match "Sent more than once", page
  end

  test "a withdrawal that arrived twice is counted beside Payouts until any staff member has dealt with it" do
    withdrawal = asked
    sign_in_staff
    sent = { recipient_id: "ben_daniel", bank: "dbs", last4: "4321", staff: User.find_by!(email: "sam@hicoach.app"), status: "paid" }
    [ 131_956, 139_956 ].each_with_index { |cents, i| withdrawal.payouts.create!(**sent, amount_cents: cents, request_id: "number #{i}", created_at: t(SUNDAY) + i.hours) }
    withdrawal.update!(status: "paid", amount_cents: 139_956, extra_cents: 131_956, extra_at: t(SUNDAY) + 2.hours)
    page
    assert_select ".admin-nav a", "Payouts (1)"
    assert_select "#sent-twice li", text: /S\$1,319\.56 is off the wallet, and the coach is told\./
    assert_equal "Mark Daniel Reyes's S$1,319.56 sent twice as dealt with? It leaves this list, and can't be put back. This moves no money.",
                 css_select("#sent-twice form").sole["data-ask"]

    2.times { post dealt_with_admin_payout_path(withdrawal) }
    assert_equal "Daniel Reyes's withdrawal that was sent twice is dealt with.", flash[:notice]
    assert_no_match "Sent more than once", page
    assert_select ".admin-nav a", "Payouts"
    assert_equal "sam@hicoach.app", withdrawal.reload.extra_dealt_by.email
    assert_equal 131_956, withdrawal.extra_cents, "the wallet stays as it is"
  end

  test "signed out, the page asks to sign in and nothing can be approved" do
    get admin_payouts_path
    assert_redirected_to admin_sign_in_path
    post approve_admin_payouts_path, params: { count: 1, total_cents: 139_956 }
    assert_redirected_to admin_sign_in_path
  end

  test "approving the list sends each payout through Airwallex, and the coach is paid" do
    with_payments do |fake|
      withdrawal = asked
      staff = sign_in_approver
      travel_to t(SUNDAY) do
        body = page
        [ "Payouts (1)", "Airwallex has <strong>S$100,000</strong> available", "<strong>S$1,399.56</strong> for 1 payout",
          "Daniel Reyes", "DBS / POSB account ending 4321", "Ready", "Approve and send S$1,399.56 in 1 payout" ].each do |text|
          assert_includes body, text
        end
        assert_select "a[href='#send']", "Go to Approve"
        assert_select "form#send button", /Approve and send/

        assert_enqueued_with(job: SendPayoutJob) do
          assert_includes approve(count: 1, total_cents: 139_956), "Approved. 1 payout is being sent: S$1,399.56 in all."
        end
        payout = withdrawal.payouts.sole
        assert_equal [ "starting", staff.id, 139_956, "ben_fixture_daniel", "dbs", "4321" ],
                     [ payout.status, payout.staff_id, payout.amount_cents, payout.recipient_id, payout.bank, payout.last4 ]
        assert_equal "sending", withdrawal.reload.status

        perform_enqueued_jobs
        assert_equal({ recipient_id: "ben_fixture_daniel", amount_cents: 139_956, request_id: payout.request_id,
                       reference: "HiCoach payout", state: "SCHEDULED", failure_reason: nil }, fake.payouts.values.sole)
        assert_equal [ "sent", fake.payouts.keys.sole, "SCHEDULED" ], payout.reload.values_at(:status, :airwallex_id, :airwallex_status)
        body = page
        [ ">Payouts</a>", "Nothing to send.", "With Airwallex", "Being sent", payout.airwallex_id, "Sam Staff" ].each do |text|
          assert_includes body, text
        end
        assert_equal 1, body.scan("Nothing to send.").size
        [ "Approve and send", "This list comes to" ].each { assert_not_includes body, _1 }
        fake.payout_becomes(payout.airwallex_id, "IN_APPROVAL")
        post check_admin_payouts_path
        assert_includes back_on_the_page, "Waiting for approval in Airwallex"
        shown = wallet
        assert_equal "On its way to your bank", shown[:withdrawals].first[:line]
        assert_equal "S$1,399.56 is on its way to your bank.", shown.dig(:on_the_way, :line)

        # Airwallex pays it, and is asked.
        fake.payout_becomes(payout.airwallex_id, "PAID")
        post check_admin_payouts_path
        assert_includes back_on_the_page, "Checked with Airwallex."
        assert_equal [ "paid", Date.new(2026, 12, 13) ], withdrawal.reload.values_at(:status, :paid_on)
        assert_equal [ "paid", t(SUNDAY) ], payout.reload.values_at(:status, :paid_at)
        assert_equal({ "amount_cents" => 139_956, "bank_account" => "DBS / POSB account ending 4321" },
                     Notification.where(user: daniel.user, kind: "payout_paid").sole.data)
        assert_includes response.body, "Paid Sun 13 Dec 2026, 10:00 am"
        shown = wallet
        assert_equal [ "Paid on Sun 13 Dec", nil, 0 ], [ shown[:withdrawals].first[:line], shown[:on_the_way], shown[:available_cents] ]
        assert_equal 10_000_000 - 139_956, fake.balance
      end
    end
  end

  test "a check that couldn't ask about every payout says so, whatever was wrong" do
    with_payments do |fake|
      asked
      sign_in_approver
      travel_to t(SUNDAY) do
        approve(count: 1, total_cents: 139_956)
        perform_enqueued_jobs
        [ Payments::OutOfReach, Payments::Unavailable, KeyError ].each do |fault|
          fake.stub(:payout, ->(*) { raise fault, "no" }) { capture_error_reports { post check_admin_payouts_path } }
          shown = CGI.unescapeHTML(back_on_the_page)
          assert_includes shown, "HiCoach couldn't check every payout with Airwallex. It asks again by itself every 5 minutes.", fault.name
          assert_not_includes shown, "Checked with Airwallex."
        end
      end
    end
  end

  test "a colleague who holds back one coach and releases another with the same amount: the page opened before sends to neither" do
    with_payments do
      daniels, meis = asked, mei_asks
      daniels.update!(amount_cents: meis.amount_cents)
      hold = ->(withdrawal) { Payouts::Hold.new(withdrawal, by: users(:priya), now: Time.current) }
      sign_in_approver
      travel_to t(SUNDAY) do
        hold.call(meis).hold!("Bank account to check")
        page
        shown = css_select("form#send input[type=hidden]").to_h { [ _1["name"], _1["value"] ] }.slice("count", "total_cents", "listed")
        assert_equal daniels.id, shown["listed"]
        hold.call(meis).release!
        hold.call(daniels).hold!("The bank asked us to wait")

        post approve_admin_payouts_path, params: shown
        assert_includes back_on_the_page, "The list changed while you were looking at it. Check it and approve again."
        assert_equal 0, Payout.count
        post approve_admin_payouts_path, params: css_select("form#send input[type=hidden]").to_h { [ _1["name"], _1["value"] ] }
        assert_equal meis, Payout.sole.withdrawal
      end
    end
  end

  test "a list that changed since the page was opened isn't sent, and nothing is sent twice" do
    with_payments do |fake|
      asked
      sign_in_approver
      travel_to t(SUNDAY) do
        assert_includes approve(count: 1, total_cents: 100), "The list changed while you were looking at it."
        assert_includes approve(count: 2, total_cents: 139_956), "The list changed while you were looking at it."
        assert_equal 0, Payout.count
        assert_no_enqueued_jobs

        approve(count: 1, total_cents: 139_956)
        assert_includes approve(count: 1, total_cents: 139_956), "There is nothing to send."
        perform_enqueued_jobs
        assert_equal 1, fake.payouts.size
      end
    end
  end

  test "while a long list is being approved the page says who is at it, and how many are with Airwallex" do
    with_payments do
      withdrawal = asked
      sign_in_approver
      travel_to t(SUNDAY) do
        get "/admin/payouts"
        assert_select "form#send [role=status][data-working^='Approving 1 payout.']", ""
        assert_not_includes response.body, "may still be getting shorter"

        other = coach_profiles(:mei).withdrawals.create!(amount_cents: 5000, status: "sending", requested_at: 1.day.ago, paid_on: Date.current)
        payout = other.payouts.create!(staff: users(:lisa), amount_cents: 5000, recipient_id: "ben_1", bank: "dbs", last4: "4321", request_id: "r1")
        page = -> { get("/admin/payouts") && CGI.unescapeHTML(css_select("main").text).squish }
        assert_includes page.call, "Lisa Moh approved 1 payout in the last 10 seconds, so this list may still be getting shorter."
        assert_includes page.call, "1 approved payout, S$50 in all: 0 with Airwallex, 1 not with Airwallex yet."
        payout.update!(status: "sent", created_at: 11.seconds.ago)
        assert_not_includes page.call, "may still be getting shorter"
        assert_includes page.call, "1 with Airwallex, 0 not with Airwallex yet."

        payout.update!(status: "starting", created_at: 29.minutes.ago)
        assert_not_includes page.call, "Waiting too long"
        payout.update!(created_at: 31.minutes.ago)
        assert_includes page.call, "1 payout approved more than 30 minutes ago isn't confirmed by Airwallex."
        assert_includes page.call, "Not with Airwallex yet Waiting too long"
        payout.update!(status: "sent")
        assert_not_includes page.call, "Waiting too long"
      end
      assert_equal "requested", withdrawal.reload.status
    end
  end

  test "while Airwallex doesn't answer, the check says so, and a payout it hasn't confirmed is said to be tried again" do
    with_payments do |fake|
      asked
      sign_in_approver
      travel_to t(SUNDAY) do
        approve(count: 1, total_cents: 139_956)
        hint = -> { page && css_select("#sending .admin-hint").text.squish }
        again = "HiCoach tries again by itself, and never sends it twice."
        assert_includes hint.call, again

        fake.down = true
        post check_admin_payouts_path
        assert_equal "Airwallex couldn't be reached, so nothing was checked. HiCoach asks again by itself every 5 minutes.", flash[:alert]
        assert_nil flash[:notice]

        fake.down = false
        perform_enqueued_jobs
        assert_not_includes hint.call, again
      end
    end
  end

  test "a payout held back by a colleague while the list is being sent: staff read how many went, and that one didn't" do
    with_payments do |fake|
      asked
      meis = mei_asks
      sign_in_approver
      travel_to t(SUNDAY) do
        balance = fake.balance
        fake.define_singleton_method(:balance_cents) do
          Payouts::Hold.new(meis, by: StaffMember.sole.user, now: Time.current).hold!("The bank asked us to wait") unless meis.reload.held?
          balance
        end
        body = approve(count: 2, total_cents: 144_956)
        assert_includes body, "Approved. 1 payout is being sent: S$1,399.56 in all."
        assert_includes body, "1 of the 2 on your list changed meanwhile, or someone else approved them, so you didn&#39;t send them."
        assert_equal daniel, Payout.sole.withdrawal.coach_profile
      end
    end
  end

  test "a payout made smaller since the coach asked says by how much, and is sent again as what is left" do
    with_payments do
      withdrawal = asked
      withdrawal.update!(amount_cents: 131_956, reduced_cents: 8000)
      sign_in_approver
      travel_to t(SUNDAY) do
        page
        assert_match(/\AS\$1,319\.56\s*less S\$80 for a payment a student gets back\z/, css_select("[aria-label='Payouts to send now'] tbody td")[1].text.strip)
        withdrawal.update!(status: "failed")
        page
        form = css_select("form[action='#{send_again_admin_payout_path(withdrawal)}']").sole
        assert_includes form["data-ask"], "Send S$1,319.56 again"
        post form["action"], params: form.css("input[type=hidden]").to_h { [ _1["name"], _1["value"] ] }
        assert_includes back_on_the_page, "S$1,319.56 is being sent again."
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
        # The page puts it beside that coach's box, and what was typed back in it.
        assert_equal [ "#{hold_admin_payout_path(daniels)} ", "reason" ], %w[data-form data-field].map { |name| css_select("[data-refused]").sole[name] }
        post hold_admin_payout_path(daniels), params: { reason: "a" * 501 }
        assert_includes back_on_the_page, "Keep the reason to 500 characters."
        assert_not daniels.reload.held?

        post hold_admin_payout_path(daniels), params: { reason: "  Checking a complaint  first " }
        body = back_on_the_page
        [ "Daniel Reyes&#39;s S$1,399.56 is held back.", "On hold", "Checking a complaint first", "Release",
          "Approve and send S$50 in 1 payout" ].each { assert_includes body, _1 }
        assert_equal [ staff.id, "Checking a complaint first", t(SUNDAY) ], daniels.reload.values_at(:held_by_id, :held_reason, :held_at)
        assert_equal "On hold while HiCoach checks it", wallet[:withdrawals].first[:line]

        # Someone who still had the list open holds it back too: the first name and reason stay.
        post hold_admin_payout_path(daniels), params: { reason: "Same here" }
        assert_includes back_on_the_page, "That payout is held back already."
        assert_equal "Checking a complaint first", daniels.reload.held_reason

        approve(count: 1, total_cents: 5000)
        perform_enqueued_jobs
        assert_equal %w[requested sending], [ daniels.reload.status, meis.reload.status ]
        assert_equal [ "ben_mei" ], fake.payouts.values.pluck(:recipient_id)
        body = page
        assert_includes body, "Every payout below is held back, so there is nothing to send until one is released."
        assert_not_includes body, "This list comes to"

        # One already with Airwallex can't be held any more.
        post hold_admin_payout_path(meis), params: { reason: "Too late" }
        assert_includes back_on_the_page, "That payout is already with Airwallex, or paid."

        delete hold_admin_payout_path(daniels)
        body = back_on_the_page
        assert_includes body, "Daniel Reyes&#39;s S$1,399.56 is back on the list."
        assert_includes body, "Approve and send S$1,399.56 in 1 payout"
        assert_equal [ nil, nil, nil ], daniels.reload.values_at(:held_by_id, :held_reason, :held_at)
      end
    end
  end

  test "Release on a page from before another hold leaves that one: nobody read its reason" do
    travel_to t(SUNDAY)
    withdrawal = asked
    hold = ->(reason) { Payouts::Hold.new(withdrawal, by: users(:priya), now: Time.current).hold!(reason) }
    hold.call("Bank account to check")
    sign_in_staff
    page
    seen = css_select("form[action='#{hold_admin_payout_path(withdrawal)}'] input[name=held_at]").sole["value"]
    travel 5.minutes
    Payouts::Hold.new(withdrawal, by: users(:priya), now: Time.current).release!
    hold.call("The bank asked us to wait")

    delete hold_admin_payout_path(withdrawal), params: { held_at: seen }
    assert_includes back_on_the_page, "That payout was held back again while the page was open, so it stays held. Read why before you release it."
    assert_equal "The bank asked us to wait", withdrawal.reload.held_reason

    delete hold_admin_payout_path(withdrawal), params: { held_at: css_select("input[name=held_at]").sole["value"] }
    assert_not withdrawal.reload.held?
  end

  test "a payout that fails stays out of the wallet and is sent again, to the coach's new bank account" do
    with_payments do |fake|
      withdrawal = asked
      sign_in_approver
      first = nil
      travel_to t(SUNDAY) do
        approve(count: 1, total_cents: 139_956)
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
        assert_equal [ 139_956, "S$1,399.56 couldn't be paid: check your bank account." ], shown[:on_the_way].values_at(:amount_cents, :line)
        assert_equal "S$1,399.56 couldn't be paid: check your bank account.", home_failed_line

        body = page
        [ "Payouts (1)", "Failed", "90101: Invalid account name/number", "to the DBS / POSB account ending 4321",
          "Send again now", "Approve and send S$1,399.56 in 1 payout", "hasn&#39;t changed their bank account since",
          "Ask Daniel to change the bank account in Wallet, in the app." ].each { assert_includes body, _1.sub("&#39;", "'") }
        number = daniel.user.whatsapp_number
        daniel.user.update!(whatsapp_number: nil)
        page
        assert_select "a[href^='https://wa.me/']", 0
        daniel.user.update!(whatsapp_number: "+12025550143")
        page
        assert_select "a[href='https://wa.me/12025550143']", "Open WhatsApp"
        # Somebody who can't sign in can't change it.
        daniel.user.update!(switched_off_at: t(SUNDAY))
        assert_not_includes page, "Ask Daniel to change"
        daniel.user.update!(switched_off_at: nil, whatsapp_number: number)
      end

      # The coach puts their bank account right. It waits for the first Sunday of the new one, and then staff send it again.
      travel_to t("2026-12-13 11:00") do
        put "/api/v1/coach/bank_account", params: { bank: "uob", account_number: "1234567890", account_name: "Daniel Reyes" },
                                          headers: auth(:daniel), as: :json
        assert_response :ok
        assert_nil home_failed_line
        body = page
        assert_includes body, "Waits: new bank account, since Sun 13 Dec. It can be sent from Sun 20 Dec"
        assert_not_includes body, "Send again now"
        assert_includes body, "None of the payouts below can be sent yet: each row says why."
        assert_not_includes body, "This list comes to"
        assert_select "form[action='#{approve_admin_payouts_path}']", 0
      end

      travel_to t("2026-12-20 11:00") do
        old_account = CoachBankAccount.new(id: SecureRandom.uuid)
        # It asks first, with the amount and the account, and sends only the amount it asked about.
        assert_not_includes page, "changed their bank account since"
        again = css_select("form[action='#{send_again_admin_payout_path(withdrawal)}']").sole
        assert_includes again["data-ask"], "Send S$1,399.56 again, to Daniel Reyes's UOB account ending 7890? This can't be taken back"
        assert_includes css_select("#approve form[action='#{approve_admin_payouts_path}']").sole["data-ask"], "Send S$1,399.56 in 1 payout?"
        asked = again.css("input[type=hidden]").to_h { [ _1["name"], _1["value"] ] }
        # Another amount, or the account the coach had before, is not what was asked about.
        [ { "total_cents" => 100_000 }, { "bank_account_id" => old_account.id } ].each do |stale|
          post send_again_admin_payout_path(withdrawal), params: asked.merge(stale)
          assert_includes back_on_the_page, "The list changed while you were looking at it."
        end
        assert_equal [ 1, "failed" ], [ withdrawal.payouts.count, withdrawal.reload.status ]
        # Nor is one made smaller by a chargeback while Airwallex is asked for its balance.
        balance = fake.balance
        fake.define_singleton_method(:balance_cents) { withdrawal.update!(amount_cents: 100_000) && balance }
        post send_again_admin_payout_path(withdrawal), params: asked
        assert_includes back_on_the_page, "The list changed while you were looking at it."
        assert_equal 1, withdrawal.payouts.count
        fake.singleton_class.remove_method(:balance_cents)
        withdrawal.update!(amount_cents: 139_956)

        post send_again_admin_payout_path(withdrawal), params: asked
        assert_includes back_on_the_page, "Daniel Reyes&#39;s S$1,399.56 is being sent again."
        perform_enqueued_jobs
        # Another approver's page still has the button.
        post send_again_admin_payout_path(withdrawal), params: asked
        assert_includes back_on_the_page, "The list changed while you were looking at it."
        assert_equal 2, withdrawal.payouts.count

        second = withdrawal.payouts.order(:created_at).last
        assert_equal [ "sent", "uob", "7890", 139_956 ], second.values_at(:status, :bank, :last4, :amount_cents)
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
        assert_includes approve(count: 1, total_cents: 139_956),
                        "Airwallex has S$1,000 and this comes to S$1,399.56. Nothing was sent"
        assert_empty fake.payouts
        assert_equal "requested", withdrawal.reload.status
        assert_no_enqueued_jobs

        fake.balance = 139_955
        assert_includes approve(count: 1, total_cents: 139_956), "Airwallex has S$1,399.55 and this comes to S$1,399.56. Nothing was sent"

        less = "in Airwallex, less than the"
        fake.balance = 139_956 + 50_000
        assert_not_includes page, less
        fake.balance -= 1
        assert_includes page, "leaves S$499.99 #{less}"

        fake.balance = 139_956 + 20_000
        body = page
        assert_includes body, "leaves S$200 in Airwallex, less than the"
        assert_includes body, "Approve and send S$1,399.56 in 1 payout"

        fake.down = true
        assert_includes page, "Airwallex couldn't be reached for the balance."
        assert_includes approve(count: 1, total_cents: 139_956), "Airwallex couldn&#39;t be reached to check the balance."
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
        assert_includes body, "None of the payouts below can be sent yet: each row says why."
        assert_not_includes body, "Approve and send"
        assert_includes approve(count: 0, total_cents: 0), "There is nothing to send."
        assert_empty fake.payouts
      end
    end
  end

  test "every table on the page scrolls inside its own box on a narrow screen, and the keyboard reaches it" do
    with_payments do
      asked
      sign_in_approver
      travel_to(t(SUNDAY)) { approve(count: 1, total_cents: 139_956) }
      perform_enqueued_jobs
      mei_asks
      mei_earns
      asked(mei, at: "2026-12-13 12:00")
      body = travel_to(t(SUNDAY)) { page }
      tables = body.scan("<table").size
      assert_operator tables, :>=, 3
      assert_equal tables, body.scan(/<div class="admin-table-scroll" role="region" tabindex="0" aria-label="[^"]+">\s*<table/).size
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
        assert_not_includes body, "Go to Approve"
        assert_includes approve(count: 1, total_cents: 139_956), "Only staff named to approve payouts can send them."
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
        assert_includes approve(count: 1, total_cents: 139_956), "Approved. 1 payout is being sent"
      end
    end
  end

  # --- Coaches who closed their account and left something only staff can settle -----------------
  # (Coach::CloseAccount.for_staff). Ben Ong has just signed up and has nothing outstanding.

  def ben = coach_profiles(:new_coach)
  def close_ben = Identity::CloseAccount.new(ben.user, now: Time.current).close!("CLOSE")

  test "a first payout whose coach's ID nobody has checked waits with a link to tick it, and isn't in the count, the total or the button" do
    with_payments do |fake|
      mei.update!(id_checked_at: nil)
      asked
      waiting = mei_asks
      sign_in_approver
      travel_to t(SUNDAY) do
        body = page
        [ "Payouts (1)", "<strong>S$1,399.56</strong> for 1 payout", "Approve and send S$1,399.56 in 1 payout" ].each { assert_includes body, _1 }
        assert_select "tr", text: /Mei Tan.*Waits: ID not checked yet/m do
          assert_select "a[href='#{admin_coach_path(mei)}#badge']", "Tick the ID on the coach's page"
        end
        assert_includes approve(count: 1, total_cents: 139_956), "Approved. 1 payout is being sent: S$1,399.56 in all."
        perform_enqueued_jobs(only: SendPayoutJob)
        assert_equal [ 139_956 ], fake.payouts.values.map { _1[:amount_cents] }
        assert_equal "requested", waiting.reload.status

        get admin_coach_path(mei)
        assert_select "#first-payout", /The first payout waits until the ID is ticked here/
        post admin_coach_verification_path(mei), params: { id: "1", note: "Saw passport" }
        get admin_coach_path(mei)
        assert_select "#first-payout", count: 0
        assert_includes page, "Approve and send S$50 in 1 payout"
      end
    end
  end

  test "while no closed coach needs anything, the page says nothing about closed accounts" do
    sign_in_staff
    travel_to t(SATURDAY)
    close_ben

    page
    assert_select "#closed-coaches", count: 0
    assert_not_includes response.body, "Closed accounts"
  end

  test "a closed coach whose student holds unused credit is at the top of the page, with what goes back and a link to remove the coach" do
    with_payments do |fake|
      sign_in_staff
      travel_to t(SATURDAY)
      # Sarah's payment went through as Ben closed, and HiCoach learns of it an hour later.
      package = Package.create!(coach_profile: ben, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "per_lesson")
      link = PackageLink.create!(coach_profile: ben, package: package)
      intent_id = Packages::Buy.new(link, users(:sarah_koh), now: Time.current).start[:intent_id]
      fake.intent_becomes(intent_id, "SUCCEEDED")
      link.update!(cancelled_at: Time.current)
      close_ben
      travel_to t(SATURDAY) + 1.hour
      PackageCreditsJob.perform_now

      page
      assert_select "section#closed-coaches[aria-labelledby=closed-coaches-title] h2#closed-coaches-title", "Closed and removed accounts that need you"
      assert_select "ul#closed-credit li", "Ben Ong: Sarah Koh has unused credit. Removing the coach pays back S$915.12."
      assert_select "ul#closed-credit li a[href=?]", admin_coach_path(ben, anchor: "removal"), "Ben Ong"
      assert_select "ul#closed-unpaid", count: 0

      # The link leads to the card that pays her back.
      get admin_coach_path(ben)
      assert_select "section#removal h2", "Remove this coach"
    end
  end

  test "a closed coach with one student who waits and one who gave up their credit: the amount is the one removing sends" do
    with_payments do |fake|
      sign_in_approver
      travel_to t(SATURDAY)
      package = Package.create!(coach_profile: ben, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "per_lesson")
      %i[sarah_koh lisa].each do |who|
        link = PackageLink.create!(coach_profile: ben, package: package)
        fake.intent_becomes(Packages::Buy.new(link, users(who), now: Time.current).start[:intent_id], "SUCCEEDED")
        link.update!(cancelled_at: Time.current)
      end
      close_ben
      travel_to t(SATURDAY) + 1.hour
      PackageCreditsJob.perform_now
      sarahs, lisas = %i[sarah_koh lisa].map { CreditBatch.find_by!(payer: users(_1), coach_profile: ben) }
      sarahs.update!(given_up_at: Time.current)

      page
      both = "S$1,830.24"
      assert_select "ul#closed-credit li", "Ben Ong: Lisa Moh has unused credit. Removing the coach pays back #{both}, " \
                                           "S$915.12 of it for credit that students gave up by closing their account."
      get admin_coach_path(ben)
      assert_includes css_select("section#removal").text.squish, "#{both} goes back to 2 students."

      # Lisa's credit has no payment behind it: hers is settled by hand, and Sarah's still goes back.
      lisas.update!(package_purchase: nil)
      page
      assert_select "ul#closed-credit li", "Ben Ong: Lisa Moh has unused credit. It has no payment behind it, so nothing goes back for it: settle it by hand. " \
                                           "Removing the coach pays back S$915.12 for credit that students gave up by closing their account."
    end
  end

  test "a closed coach with money that can't be paid out is at the top of the page, with the reason" do
    with_payments do
      sign_in_staff
      travel_to t(SATURDAY)
      # An empty wallet and no bank account: nothing stops Ben closing. A dispute is then won.
      close_ben
      CoachEarning.create!(coach_profile: ben, amount_cents: 5000, source: "chargeback_returned", earned_at: Time.current)
      travel_to t(SATURDAY) + 1.hour
      PackageCreditsJob.perform_now
      assert_empty ben.withdrawals

      page
      assert_select "section#closed-coaches h2", "Closed and removed accounts that need you"
      assert_select "ul#closed-unpaid li",
                    "Ben Ong: S$50. This is in the wallet with no bank account to pay it to, and the coach can't sign in to add one."
      assert_select "ul#closed-unpaid li a[href=?]", admin_coach_path(ben), "Ben Ong"
      assert_select "ul#closed-credit", count: 0
    end
  end

  # Student::CloseAccount.for_staff: the same notice, for a student or parent who closed their account.
  test "a closed student who holds unused credit, or whose card Airwallex hasn't removed, is in the same notice with a link to their page" do
    sarah = users(:sarah_koh)
    give_card(sarah)
    with_payments do |fake|
      sign_in_staff
      travel_to t(SATURDAY)
      fake.down = true
      Identity::CloseAccount.new(sarah, now: Time.current).close!("CLOSE")
      # Credit given back by a decision HiCoach made after she left.
      give_credit(sarah, 60, source: "decision")

      page
      assert_select "section#closed-coaches h2", "Closed and removed accounts that need you"
      assert_select "ul#closed-students li a[href=?]", admin_student_path(sarah), text: "Sarah Koh", count: 2
      assert_select "ul#closed-students li", "Sarah Koh: Unused: 1 h of credit with Daniel Reyes. It can't be booked with, and nothing pays it back by itself: settle it by hand."
      assert_select "ul#closed-students li", "Sarah Koh: The saved card (Visa ending 4242) isn't removed at Airwallex yet. HiCoach tries again every hour, and never charges it."
      assert_select "ul#closed-credit", count: 0

      # Someone on the staff list has no student page, so their name is no link to a page that isn't there.
      member = StaffMember.create!(email: "sarah@hicoach.app", user: sarah)
      page
      assert_select "ul#closed-students li", text: /\ASarah Koh: /, count: 2
      assert_select "ul#closed-students a", count: 0
      member.destroy!

      # Airwallex is back, and staff settled the credit by hand: nothing is left to say.
      fake.down = false
      CreditBatch.where(payer: sarah).update_all(paid_back_minutes: 60)
      travel_to t(SATURDAY) + 1.hour
      PackageCreditsJob.perform_now
      page
      assert_select "#closed-coaches", count: 0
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
