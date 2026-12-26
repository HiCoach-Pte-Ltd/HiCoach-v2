require "test_helper"
require_relative "admin_test_helper"

# Removing a coach from the coach's page in the admin panel, with students' unused package credit
# paid back (spec, "A coach who leaves"). Sarah Koh bought Daniel's 10 hours of tennis for S$955,
# "Paid upfront", and has used none of it: S$915.12 goes back, HiCoach's fee of S$39.88 doesn't.
class AdminCoachRemovalsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include ActiveJob::TestHelper

  def coach = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def page = CGI.unescapeHTML(response.body).squish
  def path = admin_coach_removal_path(coach)

  setup do
    @fake = Payments::Fake.new
    Payments.gateway = @fake
    travel_to t("2026-12-01 10:00")
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "upfront")
    run = Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current)
    intent_id = run.start[:intent_id]
    @fake.approve(intent_id)
    @purchase = run.finish(intent_id)
    travel_to t("2026-12-12 08:45")
  end
  teardown { Payments.gateway = nil }

  CANCELLED = "This cancelled 11 upcoming lessons, ended 3 weekly lessons, and closed 3 requests or lesson links still waiting for an answer.".freeze

  test "signed out, removing asks to sign in and changes nothing" do
    post path, params: { reason: "Gone" }
    assert_redirected_to admin_sign_in_path
    assert_nil coach.reload.removed_at
  end

  test "staff who don't approve payouts read what would go back, and can't remove the coach" do
    sign_in_staff
    get admin_coach_path(coach)
    assert_select "section#removal h2", "Remove this coach"
    assert_select "table#pay-back tbody tr", count: 1
    assert_select "table#pay-back tbody tr td", text: "Sarah Koh"
    assert_select "table#pay-back tbody tr td", text: "10 h"
    assert_select "table#pay-back tbody tr td", text: "S$915.12"
    assert_select "section#removal form", count: 0
    assert_includes page, "Only staff named to approve payouts can remove a coach."

    post path, params: { reason: "Gone" }
    assert_equal "Only staff named to approve payouts can remove a coach.", flash[:alert]
    assert_nil coach.reload.removed_at
    assert_empty CardRefund.all
  end

  test "a lesson booked after the page was opened: nobody is removed, and the answer says what is booked now" do
    sign_in_approver
    get admin_coach_path(coach)
    older = css_select("section#removal input[name=booked]").sole["value"]
    create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-15 16:00"), ends_at: t("2026-12-15 17:00"))
    post path, params: { reason: "Stopped answering students", booked: older }
    assert_equal "Nothing was done: more is booked than when you opened this page. This cancels 12 upcoming lessons, ends 3 weekly lessons, and closes 3 requests or lesson links " \
                 "still waiting for an answer. Nothing is charged. Check it below, then press again.", flash[:alert]
    assert_nil coach.reload.removed_at
    assert_not Identity::Access.refused?(coach.user)
  end

  test "an approver removes Daniel: the account is off, Sarah's money goes back once, and the page says where it stands" do
    sam = sign_in_approver
    get admin_coach_path(coach)
    assert_includes page, "S$915.12 goes back to 1 student. S$915.12 of it comes off Daniel Reyes's wallet."
    assert_select "section#removal form[action='#{path}'][data-ask] input[name=reason][required]", count: 1
    assert_select "section#removal button[type=submit]", "Remove coach and pay students back"
    assert_select "section#removal form[data-ask$=\"Money sent back can't be taken back.\"]"
    assert_includes page, "Each student is told in the app and by email what goes back."

    post path, params: { reason: " " }
    assert_equal "Write why Daniel Reyes is removed.", flash[:alert]
    assert_nil coach.reload.removed_at

    perform_enqueued_jobs(only: CardRefundsJob) { post path, params: { reason: "Stopped answering students" } }
    assert_redirected_to admin_coach_path(coach, anchor: "removal")
    assert_equal "Daniel Reyes is removed. #{CANCELLED} S$915.12 is going back to 1 student.", flash[:notice]
    assert Identity::Access.refused?(coach.user.reload)
    assert_equal [ [ @purchase.intent_id, 91_512 ] ], @fake.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
    assert_equal [ [ "removed", sam, "Stopped answering students" ] ],
                 AccountSwitch.where(user: coach.user, action: "removed").map { [ _1.action, _1.staff, _1.note ] }

    get admin_coach_path(coach)
    assert_select "h1 .admin-pill-danger", "Removed"
    assert_select "section#removal h2", "Removed"
    assert_includes page, "Removed on 12 Dec 2026."
    assert_select "table#paid-back tbody tr", count: 1
    assert_select "table#paid-back tbody tr td", text: "S$915.12"
    assert_select "table#paid-back tbody tr td", text: /Being sent by Airwallex/
    assert_select "section#account li", /Removed by Sam Staff,\s+Sat 12 Dec 2026, 8:45 am: Stopped answering students/
    assert_select "section#removal form", count: 0
    assert_select "section#account", text: /Credit and payouts aren't changed/, count: 0

    perform_enqueued_jobs(only: CardRefundsJob) { post path, params: { reason: "Again" } }
    assert_equal "Daniel Reyes is already removed.", flash[:alert]
    assert_equal 1, @fake.refunds.size
  end

  test "the sum that goes back changed since the page was opened: nobody is removed and nothing is sent until staff read it" do
    sign_in_approver
    get admin_coach_path(coach)
    seen = css_select("section#removal form input[name=cents]").sole["value"]
    assert_equal "91512", seen
    CreditBatch.find_by!(payer: sarah).update!(expires_on: Date.new(2026, 12, 11))

    post path, params: { reason: "Gone", cents: seen }
    assert_match(/\AWhat goes back to students changed while the page was open: it is S\$0 now\. Nothing was done\./, flash[:alert])
    assert_equal [ nil, false ], [ coach.reload.removed_at, Identity::Access.refused?(coach.user) ]
    assert_empty CardRefund.all

    get admin_coach_path(coach)
    post path, params: { reason: "Gone", cents: css_select("section#removal form input[name=cents]").sole["value"] }
    assert_not_nil coach.reload.removed_at
  end

  test "a wallet that can't cover it is said before, and what the coach owes after" do
    Withdrawal.create!(coach_profile: coach, amount_cents: Coach::Wallet.available_cents(coach, Time.current) - 10_000,
                       requested_at: t("2026-12-08 10:00"), paid_on: Date.new(2026, 12, 13), status: "paid")
    sign_in_approver
    get admin_coach_path(coach)
    assert_includes page, "S$915.12 of it comes off Daniel Reyes's wallet, which is S$815.12 short: HiCoach pays that, and Daniel Reyes owes it."

    post path, params: { reason: "Left" }
    get admin_coach_path(coach)
    assert_select "p#removal-owes", "Daniel Reyes owes HiCoach S$815.12. It comes off any later earnings."
  end

  test "removing Daniel while Sarah's bank asks about the payment: staff read that her money isn't sent yet" do
    sign_in_approver
    CardDispute.create!(package_purchase: @purchase, airwallex_id: "dst_1", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 95_500, opened_at: Time.current)
    post path, params: { reason: "Left" }
    assert_equal "Daniel Reyes is removed. #{CANCELLED} S$915.12 is going back to 1 student. S$915.12 of it isn't sent yet, because of a dispute with the bank: see below.",
                 flash[:notice]
  end

  test "a package paid by PayNow over 90 days ago: staff read to wait for Airwallex's answer, and only then to send it another way" do
    sign_in_approver
    @purchase.update!(paynow: true, paid_at: 91.days.ago)
    get admin_coach_path(coach)
    wait = "S$915.12 of it was paid by PayNow more than 90 days ago. Airwallex doesn't send that back as a rule, so it will most likely have to go another way. " \
           "HiCoach asks Airwallex first: wait until this page says that it was refused."
    assert_includes page.squish, wait

    post path, params: { reason: "Left" }
    assert_equal "Daniel Reyes is removed. #{CANCELLED} S$915.12 is due to 1 student. #{wait}", flash[:notice]
    # Airwallex can still make it: whoever paid Sarah by bank transfer now would have paid twice.
    assert_equal "starting", CardRefund.sole.status
    [ admin_coach_path(coach), admin_disagreements_path ].each do |shown|
      get shown
      assert_not_includes page, "HiCoach still has to send"
    end

    @fake.refuse_refund = true
    perform_enqueued_jobs(only: CardRefundsJob)
    # Nor before HiCoach would mark it: an earlier try can have gone through.
    from = Copy.time(CardRefund.sole.updated_at + 30.minutes)
    [ admin_coach_path(coach), admin_disagreements_path ].each do |shown|
      get shown
      assert_includes page.squish, "HiCoach still has to send the S$915.12 another way, but not before #{from}: until then it may still have gone through. " \
                                   "Then mark it settled by hand on Disagreements."
      assert_not_includes page, "Settled another way?"
    end
    travel 31.minutes
    [ admin_coach_path(coach), admin_disagreements_path ].each do |shown|
      get shown
      assert_includes page.squish, "Airwallex refused this: Sarah paid by PayNow more than 90 days ago. HiCoach still has to send the S$915.12 another way. " \
                                   "Then mark it settled by hand on Disagreements."
    end
    assert_includes page, "Settled another way?"

    # It may be made after all, or was given back already: nobody is told to send it.
    refund = CardRefund.sole
    [ Payments::NOTHING_SHOWN, "S$915.12 of this payment was given back at Airwallex by hand and wasn't counted here, so this wasn't sent." ].each do |reason|
      refund.update!(failure_reason: reason)
      get admin_disagreements_path
      assert_not_includes page, "HiCoach still has to send"
    end
    refund.update!(failure_reason: CardRefund::REFUSED)

    @purchase.update!(paid_at: 80.days.ago)
    get admin_coach_path(coach)
    assert_not_includes page, "more than 90 days ago"
  end

  test "a pay-back Airwallex refused is on the coach's page and on Disagreements, and an approver sends it again" do
    sign_in_approver
    @fake.refuse_refund = true
    perform_enqueued_jobs(only: CardRefundsJob) { post path, params: { reason: "Left" } }
    refund = CardRefund.sole
    assert_equal "failed", refund.status
    get admin_coach_path(coach)
    assert_includes page.squish, "Students get back what their unused package credit was worth, without HiCoach's fee, to the card or bank account they paid with. Some of it didn't go through."
    refund.update!(settled_by: users(:nina), settled_at: Time.current, settled_note: "PayNow")
    get admin_coach_path(coach)
    assert_includes page.squish, "What didn't go through was settled by hand."
    assert_not_includes page.squish, "Some of it didn't go through."
    refund.update!(settled_by: nil, settled_at: nil, settled_note: nil)

    get admin_disagreements_path
    assert_select "section.admin-card p", /S\$915\.12 to Sarah Koh's card, for unused package credit\s+with Daniel Reyes, who was removed\./
    again = refund_again_admin_coach_removal_path(coach, refund.id)
    assert_select "form[action='#{again}']", count: 1
    get admin_coach_path(coach)
    assert_select "table#paid-back form[action='#{again}'] button", "Send it again"
    assert_includes css_select("table#paid-back form[action='#{again}']").first["data-ask"], "915.12 back to Sarah Koh's card again?"
    refund.package_purchase.update!(paynow: true)
    get admin_coach_path(coach)
    assert_includes css_select("table#paid-back form[action='#{again}']").first["data-ask"], "915.12 back to Sarah Koh's bank account again?"
    perform_enqueued_jobs(only: CardRefundsJob) { post again }
    assert_equal "S$915.12 is being sent back to the bank account again.", flash[:notice]
    assert_equal "failed", refund.reload.status
    refund.package_purchase.update!(paynow: false)

    @fake.refuse_refund = false
    dispute = CardDispute.create!(package_purchase: refund.package_purchase, airwallex_id: "dst_1", stage: "RFI", status: "REQUIRES_RESPONSE",
                                  amount_cents: 95_500, opened_at: Time.current)
    [ admin_coach_path(coach), admin_disagreements_path ].each do |shown|
      get shown
      assert_select "form[action='#{again}']", count: 0
      assert_includes page.squish, "Sarah disputed this payment with the bank, so S$915.12 can't be sent now: the bank could give it back too."
    end
    dispute.update!(stage: "CHARGEBACK", status: "LOST")
    post again
    assert_equal "The bank gave Sarah S$955 of this payment back, so S$915.12 can't be sent from here. Settle by hand what is still Sarah's.", flash[:alert]
    assert_equal "failed", refund.reload.status
    dispute.update!(status: "WON")

    perform_enqueued_jobs(only: CardRefundsJob) { post again }
    assert_equal "S$915.12 is being sent back to the card again.", flash[:notice]
    assert_equal "sent", refund.reload.status
    get admin_coach_path(coach)
    assert_includes page.squish, "they paid with. It is still being sent."
    refund.update!(status: "done")
    get admin_coach_path(coach)
    assert_includes page, "Students got back what"
    assert_not_includes page, "still being sent"
    refund.update!(status: "sent")
    perform_enqueued_jobs(only: CardRefundsJob) { post again }
    assert_equal "That refund isn't waiting to be sent again.", flash[:alert]
    assert_equal 1, @fake.refunds.size
  end

  test "a student is linked to their page, and one on the staff list is named with no link, as they have no page" do
    give_credit(users(:lisa), 90)
    sign_in_approver
    named = lambda do |section, user, page|
      get admin_coach_path(coach)
      assert_select "##{section}", /#{user.name}/
      assert_select "##{section} a", { text: user.name, count: page ? 1 : 0 }
      assert_select "##{section} a[href='#{page}']", user.name if page
    end
    named.call("pay-back", sarah, admin_student_path(sarah))
    named.call("not-paid-back", users(:lisa), admin_student_path(users(:lisa)))

    [ sarah, users(:lisa) ].each_with_index { |user, i| StaffMember.create!(email: "staff#{i}@hicoach.app", user: user) }
    named.call("pay-back", sarah, nil)
    named.call("not-paid-back", users(:lisa), nil)
    post path, params: { reason: "Left" }
    named.call("paid-back", sarah, nil)
  end

  test "credit with no package payment behind it is listed as not paid back" do
    give_credit(users(:lisa), 90)
    sign_in_approver
    get admin_coach_path(coach)
    assert_select "ul#not-paid-back li", /Lisa Moh: 1 h 30 min of tennis credit,\s+from a package with no payment on record\./
    assert_includes page, "Ask Joshua before you promise the student anything."
  end

  test "before and after the press staff read that a student has credit that isn't paid back" do
    give_credit(users(:lisa), 90)
    sign_in_approver
    get admin_coach_path(coach)
    assert_select "form[action='#{path}'][data-ask*=?]", "goes back to students. 1 student has unused credit that isn't paid back."
    post path, params: { reason: "Left" }
    follow_redirect!
    assert_select ".admin-flash", /is going back to 1 student\. 1 student has unused credit that isn't paid back\. They are named below, under "Credit that is not paid back"\./
  end

  test "with only credit that isn't paid back, no page says that nobody had any" do
    give_credit(users(:lisa), 90, coach_profile: coach_profiles(:mei))
    sign_in_approver
    get admin_coach_path(coach_profiles(:mei))
    assert_select "#pay-back-total", "No money would go back."
    post admin_coach_removal_path(coach_profiles(:mei)), params: { reason: "Left" }
    follow_redirect!
    assert_select ".admin-flash", /No money goes back\. 1 student has unused credit/
    assert_not_includes page, "No student had unused"
  end

  test "what is left in a removed coach's wallet is on their page, and an earlier payout says on the Payouts page what it waits for" do
    left = Coach::Wallet.available_cents(coach, Time.current) - 91_512
    asked = Coach::Withdraw.new(coach, now: Time.current).call
    sign_in_approver
    get admin_coach_path(coach)
    assert_includes page, "What is left in the wallet is paid out 14 days later, once no student has a dispute open."
    post path, params: { reason: "Left" }
    assert_equal left, asked.reload.amount_cents

    get admin_coach_path(coach)
    assert_select "p#removal-left", text: /#{Regexp.escape(Copy.money(left))} is left in the wallet for Daniel Reyes\..*Waits until 26 Dec 2026, 14 days after the removal\./m
    get admin_payouts_path
    assert_select "section#coming td", text: /Waits until 26 Dec 2026, 14 days after the removal/

    travel_to t("2026-12-13 10:00")
    get admin_payouts_path
    assert_select "section#approve td", text: /Waits until 26 Dec 2026, 14 days after the removal/
    assert_select "section#approve td", text: /Ready/, count: 0
    assert_select "section#approve form[action='#{approve_admin_payouts_path}']", count: 0
  end
end
