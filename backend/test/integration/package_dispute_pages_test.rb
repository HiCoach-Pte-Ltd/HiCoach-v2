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

  test "Disputes lists the package, what the dispute took and what is owed, with a link to its evidence" do
    sign_in_staff
    body = page(admin_disputes_path)
    [ "Disputes (1)", "Package: 10 hours of tennis, bought Tue 1 Dec 2026, 10:00 am", sarah.name, sarah.email, "Daniel Reyes", NOTE,
      "Needs HiCoach's answer", "dst_9" ].each { assert_includes body, _1 }
    assert_select "a[href=?]", evidence_admin_dispute_path(@dispute), "Evidence"
    # On a phone the wide table scrolls inside its own box, not the page.
    assert_select "div.admin-table-scroll[role=region][tabindex='0'] table.admin-table", count: 1

    # Won: it moves down, keeps its link, and nothing is taken or owed any more.
    bank_says("CHARGEBACK", "WON", at: now + 1.day)
    body = page(admin_disputes_path)
    [ "No open disputes.", "Won: the money is back", "Package: 10 hours of tennis" ].each { assert_includes body, _1 }
    assert_not_includes body, "S$955 ("
    assert_select "a[href=?]", evidence_admin_dispute_path(@dispute), "Evidence"
  end

  test "the package's evidence: the dispute, the purchase, its credit, the lessons paid with it and the chat, with the chat's opening logged" do
    chat = Conversation.create!(coach_profile: daniel, person: sarah)
    Message.create!(conversation: chat, sent_by: "student", sender: sarah, body: "Long ago", created_at: t("2026-10-01 09:00"))
    Message.create!(conversation: chat, sent_by: "student", sender: sarah, body: "Can I buy the 10 hours?", created_at: t("2026-11-28 09:00"))
    Message.create!(conversation: chat, sent_by: "coach", sender: daniel.user, body: "See you on Wednesday", created_at: t("2026-12-01 18:00"))
    @purchase.card_refunds.create!(amount_cents: 12_000, status: "done", created_at: t("2026-12-10 09:00"))
    first = Lesson.find_by!(starts_at: t("2026-12-02 13:00"))
    staff = sign_in_staff

    body = page(evidence_admin_dispute_path(@dispute))
    assert_select "h1", "Evidence for a disputed package"
    assert_select "title", /Evidence: Sarah Koh with Daniel Reyes/
    [ "dst_9", "fraudulent", "Needs HiCoach's answer", "10 hours of tennis", "Tue 1 Dec 2026, 10:00 am", "Sarah Koh, #{sarah.email}",
      "Daniel Reyes, #{daniel.user.email}", "S$120, sent to the card (decided Thu 10 Dec 2026, 9:00 am)",
      "send it with the answer in Airwallex.", "Your opening of the chat is logged.",
      "From 30 days before the purchase until now.", "Can I buy the 10 hours?", "See you on Wednesday" ].each { assert_includes body, _1 }
    { "Charged to the card" => "S$955", "Credit bought" => "10 h", "Last day to book with it" => "30 Nov 2027", "Used by lessons" => "4 h",
      "Held by booked lessons" => "0 min", "Unused, free to book" => "0 min",
      "Unused, taken while the bank has the payment" => "6 h" }.each { |label, value| assert_select "dt:contains(?) + dd", label, value }
    assert_select "tbody tr", count: 4
    assert_select "tbody tr:first-child" do
      assert_select "td a[href=?]", admin_lesson_path(first), "Wed 2 Dec 2026, 1:00 pm"
      assert_select "td", text: "Wed 2 Dec 2026, 1:00 pm to 2:00 pm"
      assert_select "td", text: "Sarah Koh"
      assert_select "td", text: "1 h", count: 2
      assert_select "td", text: "Taught"
    end
    assert_not_includes body, "Long ago", "the chat from 30 days before the purchase only"
    assert_operator body.index("Can I buy the 10 hours?"), :<, body.index("See you on Wednesday"), "oldest first"
    # A package has no history, calendars or reports of its own: each lesson's are on the lesson's page.
    %w[History Calendars Reports].each { assert_select "h2", { text: _1, count: 0 } }
    assert_select "button[onclick='window.print()']", "Print or save as PDF"
    assert_equal [ [ staff.id, chat.id ] ], ChatOpening.pluck(:staff_id, :conversation_id)
  end

  test "a package's evidence with no lesson and no chat says so; signed out or off the staff list, the page asks to sign in" do
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 40_000, payout: "per_lesson")
    run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), users(:lisa), now: Time.current)
    intent_id = run.start[:intent_id]
    @fake.approve(intent_id)
    run.finish(intent_id)
    @fake.dispute_becomes("dst_10", intent_id: intent_id, stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 40_000)
    asked = Payments::Chargeback.new("dst_10", now: Time.current).call
    sam = sign_in_staff

    body = page(evidence_admin_dispute_path(asked))
    [ "The bank is asking for information", "5 hours of tennis", "No lesson holds or has used this package's credit.",
      "No messages from 30 days before the purchase until now." ].each { assert_includes body, _1 }
    assert_select "dt:contains(?) + dd", "Unused, free to book", "5 h"
    assert_not_includes body, "Your opening of the chat is logged."
    assert_equal 0, ChatOpening.count

    Conversation.create!(coach_profile: daniel, person: users(:lisa))
    Admin::StaffList.new(by: User.create!(email: "lee@hicoach.app", name: "Lee Staff", roles: %w[admin])).remove!(StaffMember.active.find_by!(user: sam))
    get evidence_admin_dispute_path(asked)
    assert_redirected_to admin_sign_in_path
    get evidence_admin_dispute_path(@dispute)
    assert_redirected_to admin_sign_in_path
    assert_equal 0, ChatOpening.count, "nobody who may not read the page opened the chat"
  end

  test "an id that is no dispute's is not found" do
    sign_in_staff
    get evidence_admin_dispute_path(SecureRandom.uuid)
    assert_response :not_found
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
      "S$366.04", "the bank took back the payment for the package", "Paid to HiCoach",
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
    assert_includes body, "S$366.04 for credit used from the package bought on Tue 1 Dec 2026, 10:00 am (the bank took back the payment for the package)."
    assert_equal 0, Admin::Students::Page.new(sarah, now: now).spent_cents
  end

  test "Your card, in the app and on the web: the line, the total, and no Pay now for it" do
    give_card(sarah)
    sarah.update!(password: "correct-horse")
    line = "S$366.04 for the credit you used with Daniel isn't paid: your bank took back the payment for the package. " \
           "Message HiCoach on WhatsApp at +65 9737 5966 to pay it."

    get "/api/v1/student/card", headers: auth(:sarah_koh)
    assert_response :ok
    assert_equal({ "title" => "S$366.04 to pay", "lines" => [ { "line" => line, "approve" => nil } ],
                   "hint" => "You can't book another lesson until this is paid.", "pay_button" => nil,
                   "help" => { "label" => "Message HiCoach", "url" => "https://wa.me/6597375966" } }, response.parsed_body["owed"])

    post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: "/account/card" }
    get "/account/card"
    assert_response :ok
    assert_select "section.web-ask h2", text: "S$366.04 to pay"
    assert_select "section.web-ask p", text: /#{Regexp.escape(line)}/
    assert_select %(section.web-ask a.web-button[href="https://wa.me/6597375966"]), text: "Message HiCoach"
    assert_select "form[action='/account/card/pay']", count: 0
  end
end
