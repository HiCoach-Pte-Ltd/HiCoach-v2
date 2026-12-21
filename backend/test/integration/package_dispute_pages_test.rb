require "test_helper"
require_relative "admin/admin_test_helper"

# What people read when a student has disputed a package's payment with their bank (spec, "Chargebacks",
# Joshua, 21 Dec 2026; the rules are in test/services/packages/chargeback_test.rb). Sarah Koh bought Daniel's
# 10 hours of tennis for S$955 on Tue 1 Dec 2026, "Paid upfront", used 4 hours, and her bank took the payment
# back on Sat 12 Dec: 6 hours of credit are taken, S$549.08 is off Daniel's wallet and she owes S$366.04.
class PackageDisputePagesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  NOTE = "S$955 (6 h of unused credit taken from the student, S$549.08 off the coach's wallet; " \
         "the student owes S$366.04 for the credit used)".freeze

  def now = t("2026-12-12 08:45")
  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)

  setup do
    @fake = Payments::Fake.new
    Payments.gateway = @fake
    travel_to t("2026-12-01 10:00")
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "upfront")
    run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
    intent_id = run.start[:intent_id]
    @fake.approve(intent_id)
    @purchase = run.finish(intent_id)
    %w[2026-12-02 2026-12-03 2026-12-04 2026-12-05].each do |day|
      travel_to t("#{day} 09:00")
      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("#{day} 13:00"), ends_at: t("#{day} 14:00"))
      travel_to lesson.ends_at
      lesson.update!(status: "completed")
    end
    @dispute = bank_says("CHARGEBACK", "REQUIRES_RESPONSE", at: now)
  end
  teardown { Payments.gateway = nil }

  def bank_says(stage, status, at:)
    travel_to at
    @fake.dispute_becomes("dst_9", intent_id: @purchase.intent_id, stage: stage, status: status, amount_cents: 95_500)
    Payments::Chargeback.new("dst_9", now: Time.current).call
  end

  def owed = UnpaidCharge.find_by!(package_purchase: @purchase)

  def page(path)
    get path
    assert_response :ok
    CGI.unescapeHTML(response.body)
  end

  test "Disputes lists the package, what the dispute took and what is owed, with no evidence page" do
    sign_in_staff
    body = page(admin_disputes_path)
    [ "Disputes (1)", "Package: 10 hours of tennis, bought Tue 1 Dec 2026, 10:00 am", sarah.name, sarah.email, "Daniel Reyes", NOTE,
      "Needs HiCoach's answer", "dst_9" ].each { assert_includes body, _1 }
    assert_not_includes body, "Evidence</a>"
    # On a phone the wide table scrolls inside its own box, not the page.
    assert_select "div.admin-table-scroll[role=region][tabindex='0'] table.admin-table", count: 1
    get evidence_admin_dispute_path(@dispute)
    assert_response :not_found

    # Won: it moves down, and nothing is taken or owed any more.
    bank_says("CHARGEBACK", "WON", at: now + 1.day)
    body = page(admin_disputes_path)
    [ "No open disputes.", "Won: the money is back", "Package: 10 hours of tennis" ].each { assert_includes body, _1 }
    assert_not_includes body, "S$955 ("
  end

  test "Disputes says when part of the payment had gone back to the card already" do
    @purchase.card_refunds.create!(amount_cents: 12_000)
    sign_in_staff
    assert_includes page(admin_disputes_path), "the student owes S$366.04 for the credit used; S$120 of this payment was already " \
                                               "refunded to the card: it is not in what the student owes, settle it by hand)"
  end

  test "Unpaid lessons lists what she owes for the credit used, and an approver can only mark it paid to HiCoach" do
    sign_in_approver
    body = page(admin_unpaid_lessons_path)
    [ "Unpaid (1)", "Credit used from 10 hours of tennis, bought Tue 1 Dec 2026, 10:00 am", sarah.name, sarah.email, "Daniel Reyes",
      "S$366.04", "package disputed", "Paid to HiCoach",
      "confirm('Mark Sarah Koh\\'s S\\$366.04 as paid to HiCoach? Daniel Reyes was paid already.')" ].each { assert_includes body, _1 }
    assert_not_includes body, "Paid the coach directly</button>"
    assert_not_includes body, "HiCoach pays the coach</button>"
    assert_select "div.admin-table-scroll[role=region][tabindex='0'] table.admin-table", count: 1

    # The buttons that aren't shown are refused all the same, and pay the coach nothing.
    earned = daniel.coach_earnings.sum(:amount_cents)
    post cover_admin_unpaid_lesson_path(owed)
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), Payments::Unpaid::COACH_KEPT
    post paid_admin_unpaid_lesson_path(owed), params: { to: "coach" }
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), Payments::Unpaid::COACH_KEPT
    assert_not owed.paid?

    post paid_admin_unpaid_lesson_path(owed), params: { to: "hicoach" }
    follow_redirect!
    body = CGI.unescapeHTML(response.body)
    [ "Sarah Koh's S$366.04 is marked as paid to HiCoach.", "Nothing is owed.", "To HiCoach, marked by Sam Staff",
      "Credit used from 10 hours of tennis" ].each { assert_includes body, _1 }
    assert_equal earned, daniel.coach_earnings.sum(:amount_cents)

    # The Disputes page says she has paid.
    assert_includes page(admin_disputes_path), "the student paid S$366.04 for the credit used"
  end

  test "the student's page in the admin panel says what she owes and why, and counts the bank's money as not spent" do
    sign_in_staff
    body = page(admin_student_path(sarah))
    assert_includes body, "S$366.04 for credit used from the package bought on Tue 1 Dec 2026, 10:00 am (package disputed)."
    assert_equal 0, Admin::Students::Page.new(sarah, now: now).spent_cents
  end

  test "Your card, in the app and on the web: the line, the total, and no Pay now for it" do
    give_card(sarah)
    sarah.update!(password: "correct-horse")
    line = "S$366.04 for the credit you used with Daniel isn't paid: your bank took back the payment for the package. " \
           "Message HiCoach on WhatsApp to pay it."

    get "/api/v1/student/card", headers: auth(:sarah_koh)
    assert_response :ok
    assert_equal({ "title" => "S$366.04 to pay", "lines" => [ { "line" => line, "approve" => nil } ],
                   "hint" => "You can't book another lesson until this is paid.", "pay_button" => nil }, response.parsed_body["owed"])

    post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: "/account/card" }
    get "/account/card"
    assert_response :ok
    assert_select "section.web-ask h2", text: "S$366.04 to pay"
    assert_select "section.web-ask p", text: /#{Regexp.escape(line)}/
    assert_select "form[action='/account/card/pay']", count: 0
  end
end
