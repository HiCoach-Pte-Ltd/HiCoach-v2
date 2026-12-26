require "test_helper"

# The emails to staff about work that waits in the panel (StaffWork): new ones by ReportAlertJob, the rest by StaffWorkJob.
class StaffWorkTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup { travel_to t("2026-12-14 08:38") }

  def disagreement(lesson, reason)
    Disagreement.create!(lesson: lessons(lesson), opened_by: users(:priya), side: "student", opened_at: Time.current, reason: reason)
  end

  def payment
    (@payment ||= CardPayment.create!(lesson: lessons(:priya_done), payer: users(:priya), payment_card: give_card(users(:priya)), amount_cents: 8765, status: "charged"))
  end

  def dispute(id, respond_by:, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE")
    CardDispute.create!(card_payment: payment, airwallex_id: id, stage: stage, status: status, amount_cents: 8765, opened_at: Time.current, respond_by: respond_by)
  end

  def soon = perform_enqueued_jobs { ReportAlertJob.perform_now }
  def morning = perform_enqueued_jobs { StaffWorkJob.perform_now }
  def last = ActionMailer::Base.deliveries.last
  def words = last.text_part.decoded

  test "a disagreement isn't emailed at once, but counted each morning until it is decided" do
    waiting = disagreement(:priya_done, "We stopped early")
    assert_no_emails { soon }
    2.times { assert_emails(1) { morning } }
    assert_equal [ [ "hello@hicoach.app" ], "HiCoach: work is waiting" ], [ last.to, last.subject ]
    assert_includes words, "1 disagreement about a lesson waits. Open the list: #{WebAddress.base}/admin/disagreements"
    [ "Priya", "Daniel", "stopped", "S$" ].each { assert_not_includes last.to_s, _1 }

    waiting.update!(decided_at: Time.current, decided_by: users(:nina), outcome: "unchanged", decision: "It stays")
    assert_no_emails { morning }
  end

  test "the coaches whose ID waits are counted each morning, once each, until staff have looked" do
    %w[front back].each { |side| IdPicture.create!(coach_profile: coach_profiles(:mei), side: side, key: "ids/#{side}", content_type: "image/jpeg", sent_at: Time.current) }
    assert_no_emails { soon }
    assert_emails(1) { morning }
    assert_includes words, "1 coach's ID waits to be checked. Open the list: #{WebAddress.base}/admin/payouts"
    assert_not_includes last.to_s, "Mei"
    IdPicture.update_all(delete_at: Time.current)
    assert_no_emails { morning }
  end

  test "a morning's list that waited for the mail server until the next day isn't sent: that day has its own" do
    disagreement(:priya_done, "We stopped early")
    StaffWorkJob.perform_now
    travel 1.day
    assert_no_emails { perform_enqueued_jobs }
    assert_emails(1) { morning }
  end

  test "a bank's dispute is told once it has a day to answer by, and again when the bank asks again at its next stage" do
    asked = dispute("dst_1", stage: "RFI", respond_by: nil)
    assert_no_emails { soon }
    asked.update!(respond_by: t("2026-12-17 17:00"))
    assert_emails(1) { soon }
    assert_equal "HiCoach: a bank needs an answer", last.subject
    assert_includes words, "1 bank dispute needs HiCoach's answer. The date to answer by is Thu 17 Dec, 5:00 pm. Open the list: #{WebAddress.base}/admin/disputes"

    assert_no_emails { soon }
    asked.update!(status: "CHALLENGED")
    assert_no_emails { soon }
    asked.update!(stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", respond_by: t("2026-12-28 17:00"))
    assert_emails(1) { soon }
    assert_includes words, "Mon 28 Dec, 5:00 pm"
  end

  test "each morning the counts of what waits, with the panel's pages, and no name or amount" do
    dispute("dst_1", respond_by: t("2026-12-20 17:00"))
    dispute("dst_2", respond_by: t("2026-12-17 17:00"))
    dispute("dst_3", respond_by: t("2026-12-15 17:00"), status: "CHALLENGED")
    CardRefund.create!(card_payment: payment, amount_cents: 4321, status: "failed")
    another = CardPayment.create!(lesson: lessons(:mei_nina_completed), payer: users(:priya), payment_card: payment.payment_card, amount_cents: 4321, status: "charged")
    CardRefund.create!(card_payment: another, amount_cents: 4321, status: "failed", failure_reason: Payments::SendRefund::DISPUTED)
    UnpaidCharge.create!(lesson: lessons(:chloe_today), payer: users(:lisa), amount_cents: 8765, reason: "declined")
    disagreement(:priya_done, "Short")
    disagreement(:mei_nina_completed, "Late")
    withdrawals(:daniel_last_sunday).update!(status: "requested")

    2.times { assert_emails(1) { morning } }
    assert_equal "HiCoach: work is waiting", last.subject
    [ "2 bank disputes need HiCoach's answer. The earliest date to answer by is Thu 17 Dec, 5:00 pm. Open the list: #{WebAddress.base}/admin/disputes",
      "2 disagreements about lessons wait. Open the list: #{WebAddress.base}/admin/disagreements",
      "1 card refund can be sent now: the bank has finished. Open the list: #{WebAddress.base}/admin/disagreements",
      "1 card refund didn't go through. Open the list: #{WebAddress.base}/admin/disagreements",
      "1 payout waits to be approved. Open the list: #{WebAddress.base}/admin/payouts",
      "1 case is on Unpaid. Open the list: #{WebAddress.base}/admin/unpaid_lessons" ].each { assert_includes words, _1 }
    [ "Priya", "Lisa", "Daniel", "S$", "87.65", "43.21", "5,034" ].each { assert_not_includes last.to_s, _1 }
  end

  test "an accepted enquiry is counted each morning until its refund is recorded" do
    accepted = dispute("dst_1", stage: "RFI", status: "ACCEPTED", respond_by: nil)
    assert_emails(1) { morning }
    assert_includes words, "1 refund of a bank's enquiry waits to be recorded. Open the list: #{WebAddress.base}/admin/disputes"
    assert_equal 1, StaffWork.disputes_count
    accepted.update!(refunded_cents: 8765, refund_recorded_by: users(:nina), refund_recorded_at: Time.current)
    assert_no_emails { morning }
  end

  test "a dispute whose day to answer has passed is the bank's, so no email asks for it" do
    dispute("dst_1", respond_by: t("2026-12-11 17:00"))
    assert_no_emails { morning }
  end

  test "the test site sends none, and tells once an address is set" do
    ENV["HICOACH_STAGING"] = "1"
    disagreement(:priya_done, "Short")
    dispute("dst_1", respond_by: t("2026-12-17 17:00"))
    assert_no_emails { soon && morning }
    ENV["REPORTS_EMAIL"] = "alerts@hicoach.app"
    assert_emails(1) { soon }
  ensure
    %w[HICOACH_STAGING REPORTS_EMAIL].each { ENV.delete(_1) }
  end
end
