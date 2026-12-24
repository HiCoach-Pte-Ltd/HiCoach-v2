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

  test "signed out, the page asks to sign in" do
    get admin_disputes_path
    assert_redirected_to admin_sign_in_path
  end

  test "the page lists each dispute, the bar counts those needing an answer, and one that is over moves down" do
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

  test "the page says how many are over when it doesn't show them all, and opens them all" do
    sign_in_staff
    first = disputed(status: "WON")
    CardDispute.create!(first.attributes.except("id", "created_at", "updated_at").merge("airwallex_id" => "dst_2", "status" => "LOST"))
    get admin_disputes_path
    assert_not_includes response.body, "are shown."
    stub_const(Admin::DisputesController, :OVER_SHOWN, 1) do
      get admin_disputes_path
      assert_includes response.body, "The last 1 are shown."
      assert_select "[aria-label='Disputes that are over'] tbody tr", 1
      get css_select("a").find { _1.text == "All 2 over" }["href"]
      assert_select "[aria-label='Disputes that are over'] tbody tr", 2
      assert_not_includes response.body, "are shown."
    end
  end

  test "the bank only asking for information is worded as that, and takes nothing" do
    sign_in_staff
    disputed(stage: "RFI", reason: nil)
    get admin_disputes_path
    assert_includes response.body, "The bank is asking for information"
    assert_includes response.body, "not given"
    assert_not_includes response.body, "(off the coach"
  end
end
