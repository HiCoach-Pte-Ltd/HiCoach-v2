require "test_helper"
require_relative "admin_test_helper"

# Disputes in the admin panel (spec, "Chargebacks in the app", 9 Dec 2026): how HiCoach's staff are
# told that a student has disputed a card charge with their bank.
class AdminDisputesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def sarah = users(:sarah_koh)

  # Sarah Koh's lesson on Tue 8 Dec, charged S$80, and the dispute of it.
  def disputed(**attributes)
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"))
    payment = CardPayment.create!(lesson: lesson, payer: sarah, payment_card: give_card(sarah), status: "charged",
                                  amount_cents: 8000, charged_cents: 8000, intent_id: "int_1")
    dispute = CardDispute.create!({ card_payment: payment, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                                    amount_cents: 8000, reason: "PRODUCT_NOT_RECEIVED", respond_by: t("2026-12-20 10:00"),
                                    opened_at: t("2026-12-12 08:45") }.merge(attributes))
    if dispute.money_taken?
      dispute.coach_earnings.create!(coach_profile: lesson.coach_profile, lesson: lesson, source: "chargeback", amount_cents: -8000, earned_at: dispute.opened_at)
    end
    dispute
  end

  # The end of a table this wide is out of sight on a computer.
  test "where a dispute stands is beside the day to answer it by" do
    disputed
    sign_in_staff
    travel_to(t("2026-12-12 09:00")) { get admin_disputes_path }
    table = css_select("[aria-label='Open disputes'] table").first
    assert_equal [ "What was paid for", "Answer by", "Where it stands" ], table.css("thead th").first(3).map(&:text)
    assert_includes table.css("tbody tr").first.css("td")[2].text, "Needs HiCoach's answer"
  end

  test "signed out, the page asks to sign in" do
    get admin_disputes_path
    assert_redirected_to admin_sign_in_path
  end

  test "the page lists each dispute, the bar counts those needing an answer, and one that is over moves down" do
    travel_to t("2026-12-15 10:00")
    sign_in_staff
    get admin_disputes_path
    assert_response :ok
    assert_select ".admin-empty", "No open disputes."
    assert_includes response.body, ">Disputes</a>"

    dispute = disputed
    get admin_disputes_path
    assert_includes response.body, "Disputes (1)"
    [ sarah.name, sarah.email, "Daniel Reyes", "S$80 (off the coach&#39;s wallet)", "product not received",
      "Needs HiCoach&#39;s answer", "Tue 8 Dec 2026, 10:00 am", "Sun 20 Dec 2026, 10:00 am", "dst_1" ].each do |text|
      assert_includes response.body, text
    end
    [ admin_student_path(sarah), admin_coach_path(coach_profiles(:daniel)) ].each { assert_select "tbody a[href=?]", _1 }
    assert_equal [ [ "Tue 8 Dec 2026, 10:00 am", admin_lesson_path(dispute.card_payment.lesson) ], [ "Evidence", evidence_admin_dispute_path(dispute) ] ],
                 css_select("tbody td:first-child a").map { [ _1.text, _1["href"] ] }
    assert_not_includes response.body, "No open disputes."

    dispute.update!(status: "CHALLENGED")
    get admin_disputes_path
    assert_includes response.body, "Answered, waiting for the bank"
    assert_includes response.body, ">Disputes</a>"

    dispute.update!(status: "WON")
    get admin_disputes_path
    assert_includes response.body, "No open disputes."
    assert_includes response.body, "Won: the money is back"
    assert_not_includes response.body, "(off the coach"
  end

  test "a dispute to answer says how near its day is, and stands above one that is answered" do
    dispute = disputed
    CardDispute.create!(dispute.attributes.except("id").merge("airwallex_id" => "dst_0", "status" => "CHALLENGED", "respond_by" => t("2026-12-15 10:00")))
    { "2026-12-18 23:00" => nil, "2026-12-19 08:00" => "Tomorrow", "2026-12-20 00:30" => "Today", "2026-12-20 10:01" => "Too late" }.each do |now, near|
      travel_to t(now)
      sign_in_staff
      get admin_disputes_path
      assert_equal [ near ].compact, css_select("td .admin-danger").map(&:text), now
      assert_operator response.body.index("dst_1"), :<, response.body.index("dst_0")
    end
  end

  test "one whose day is over no longer asks for an answer, and stays, counted, under those that can still be answered" do
    missed = disputed
    asked = CardDispute.create!(missed.attributes.except("id").merge("airwallex_id" => "dst_0", "stage" => "RFI", "respond_by" => t("2026-12-21 10:00")))
    says = -> { css_select("tbody tr").map { |row| [ row.text[/dst_\d/], row.css("td")[2].text.squish ] } }
    travel_to t("2026-12-20 10:01")
    sign_in_staff
    get admin_disputes_path
    assert_equal [ [ "dst_0", "The bank is asking for information" ], [ "dst_1", "HiCoach didn't answer in time" ] ], says.call
    assert_includes response.body, "Disputes (2)"

    travel_to t("2026-12-21 10:01")
    get admin_disputes_path
    assert_equal [ [ "dst_1", "HiCoach didn't answer in time" ], [ "dst_0", "HiCoach didn't answer in time" ] ], says.call

    missed.update!(status: "PENDING_DECISION")
    asked.update!(status: "EXPIRED")
    get admin_disputes_path
    assert_equal({ "dst_1" => "The card network is deciding", "dst_0" => "Not answered in time Only staff named to approve payouts can end this enquiry." }, says.call.to_h)
  end

  test "the page says how many are over when it doesn't show them all, and opens them all" do
    sign_in_staff
    first = disputed(status: "WON")
    CardDispute.create!(first.attributes.except("id", "created_at", "updated_at").merge("airwallex_id" => "dst_2", "status" => "LOST"))
    get admin_disputes_path
    assert_not_includes response.body, "are shown."
    stub_const(Admin::DisputesController, :OVER_SHOWN, 1) do
      get admin_disputes_path
      assert_includes response.body, "The last 1 are shown."
      assert_equal [ "dst_2" ], css_select("[aria-label='Disputes that are over'] tbody td:last-child").map(&:text), "the one that ended last"
      get css_select("a").find { _1.text == "All 2 over" }["href"]
      assert_select "[aria-label='Disputes that are over'] tbody tr", 2
      assert_not_includes response.body, "are shown."
    end
  end

  test "the bank only asking for information is worded as that, and takes nothing" do
    travel_to t("2026-12-15 10:00")
    sign_in_staff
    disputed(stage: "RFI", reason: nil)
    get admin_disputes_path
    assert_includes response.body, "The bank is asking for information"
    assert_includes response.body, "not given"
    assert_not_includes response.body, "(off the coach"
  end

  test "an enquiry HiCoach accepted stands with the open ones and counts until its refund is recorded" do
    sign_in_approver
    dispute = disputed(stage: "RFI", status: "ACCEPTED", respond_by: nil)
    waits = -> do
      get admin_disputes_path
      [ css_select("[aria-label='Open disputes'] tbody tr").size, css_select("[aria-label='Disputes that are over'] tbody tr").size, css_select("nav a").map(&:text).grep(/Disputes/) ]
    end
    assert_equal [ 1, 0, [ "Disputes (1)" ] ], waits.call
    assert_select "[aria-label='Open disputes'] a", text: "Record the refund"

    # A part of it recorded is a refund recorded: another one can still be, from below.
    dispute.update!(refunded_cents: 5000, refund_recorded_by: users(:nina), refund_recorded_at: Time.current)
    assert_equal [ 0, 1, [ "Disputes" ] ], waits.call
    assert_select "a", text: "Record the refund"

    # The bank took the money after all and keeps it, so there is nothing to record.
    dispute.update!(refunded_cents: 0, refund_recorded_by: nil, refund_recorded_at: nil, stage: "CHARGEBACK", status: "LOST", enquiry_accepted: true)
    assert_equal [ 0, 1, [ "Disputes" ] ], waits.call
  end

  test "money taken before the lesson: its refund counts once the lesson is charged, when it can be recorded" do
    sign_in_approver
    dispute = disputed(stage: "RFI", status: "ACCEPTED", respond_by: nil)
    dispute.card_payment.update!(taken_early_at: t("2026-12-05 09:00"), status: "held")
    get admin_disputes_path
    assert_includes response.body, ">Disputes</a>"
    CoachEarning.create!(coach_profile: coach_profiles(:daniel), lesson: dispute.lesson, source: "lesson_charge", amount_cents: 7612, earned_at: Time.current)
    dispute.card_payment.update!(status: "charged")
    get admin_disputes_path
    assert_includes response.body, "Disputes (1)"
  end

  test "with nothing ticked staff come back to the refunds, and with Airwallex out of reach they read what wasn't done" do
    sign_in_approver
    with_payments do |fake|
      dispute = disputed(stage: "RFI", status: "ACCEPTED", respond_by: nil, opened_at: 1.hour.ago)
      fake.captured << [ "int_1", 8000 ]
      fake.dispute_becomes("dst_1", intent_id: "int_1", stage: "RFI", status: "ACCEPTED", amount_cents: 8000)
      fake.refund_in_web_app("int_1", 8000)
      post record_refund_admin_dispute_path(dispute)
      assert_redirected_to refunds_admin_dispute_path(dispute)
      follow_redirect!
      assert_select "[data-refused]", "Tick each refund that was made for the bank's enquiry."
      assert_select "input[name='refund_ids[]']", 1

      fake.down = true
      post record_refund_admin_dispute_path(dispute), params: { refund_ids: [ css_select("input[name='refund_ids[]']").sole["value"] ] }
      assert_equal "Airwallex can't be reached just now, so nothing is recorded. Try again in a few minutes.", flash[:alert]
      post end_enquiry_admin_dispute_path(dispute), params: { note: "Closed" }
      assert_equal "Airwallex can't be reached just now, so nothing is changed. Try again in a few minutes.", flash[:alert]
      assert_equal 0, dispute.reload.refunded_cents
    end
  end

  test "staff say that no refund was made for an accepted enquiry, and it no longer counts" do
    sign_in_approver
    dispute = disputed(stage: "RFI", status: "ACCEPTED", respond_by: nil)
    get admin_disputes_path
    assert_select "form[action=?] button", no_refund_admin_dispute_path(dispute), text: "No refund was made"
    assert_equal "No refund was made to Sarah Koh for the enquiry about S$80? Look in Airwallex's web app first. Then this doesn't count as waiting any more. " \
                 "A refund made later can still be recorded. If the coach is removed, HiCoach asks again before the last payout.",
                 css_select("form[action='#{no_refund_admin_dispute_path(dispute)}']").sole["data-ask"]
    post no_refund_admin_dispute_path(dispute)
    assert_equal "Noted. This doesn't count as waiting any more.", flash[:notice]
    get admin_disputes_path
    assert_select "[aria-label='Disputes that are over'] a", text: "Record the refund"
    assert_select "nav a", text: "Disputes"

    # A coach removed since is asked about once more: the last payout waits for the answer.
    dispute.coach_profile.update!(removed_at: 1.minute.from_now)
    travel 2.minutes
    post no_refund_admin_dispute_path(dispute)
    assert_equal "Noted. The coach's last payout doesn't wait for this any more.", flash[:notice]
  end
end
