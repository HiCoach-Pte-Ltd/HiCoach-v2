require "test_helper"

# Staff accept a bank's enquiry and refund it in Airwallex's web app before HiCoach has heard of it (its message was lost or
# late). The refund is found from the time Airwallex says the enquiry came. Sarah's S$80 lesson with Daniel was taught and
# paid. The enquiry came at 9:00:00.4 am, the refund is made at 9:00 am or later, and HiCoach hears of both at 9:03 am.
class PaymentsRefundedBeforeHeardTest < ActiveSupport::TestCase
  setup do
    travel_to t("2026-12-12 08:45")
    give_card(sarah)
    @bank = Payments.gateway = Payments::Fake.new
    @staff = User.create!(name: "Ann", email: "ann@hicoach.app", password: "correct horse battery")
    StaffMember.create!(email: @staff.email, user: @staff, approves_payouts: true)
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
    travel_to t("2026-12-16 10:00")
    CardHoldsJob.perform_now
    travel_to t("2026-12-17 11:05")
    CardChargesJob.perform_now
    assert_equal [ "charged", 8000 ], [ payment.status, payment.charged_cents ]
    @before = coach_has
    travel_to came
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def came = t("2026-12-18 09:00")
  def heard = t("2026-12-18 09:03")
  def payment = @lesson.card_payments.sole
  def coach_has = daniel.coach_earnings.sum(:amount_cents)
  def off = @before - coach_has
  def dispute(id = "dst_1") = CardDispute.find_by!(airwallex_id: id)
  def chargeback(id = "dst_1") = Payments::Chargeback.new(id, now: Time.current)

  def enquiry(cents = 8000, id: "dst_1", **options)
    @bank.dispute_becomes(id, intent_id: payment.intent_id, stage: "RFI", status: "ACCEPTED", amount_cents: cents, **options)
  end

  def refund_at(time, cents = 8000)
    travel_to(time)
    @bank.refund_in_web_app(payment.intent_id, cents)
  end

  def hear(id = "dst_1") = travel_to(heard) && chargeback(id).call
  def offered(id = "dst_1") = chargeback(id).refunds_to_record(by: @staff).map { _1.refund.id }
  def record(*ids, id: "dst_1") = chargeback(id).record_refund(ids, by: @staff)
  def refused(&) = assert_raises(Admin::Refused, &).message

  test "a refund made before HiCoach heard of the enquiry is found and comes off the coach, once" do
    enquiry
    made = refund_at(came + 1.minute)
    hear
    assert_equal [ made ], offered
    record(made)
    assert_equal [ 8000, 8000, [ made ] ], [ off, dispute.refunded_cents, dispute.recorded_refund_ids ]
    assert_equal "There is no refund to record for this one.", refused { record(made) }
    assert_equal 8000, off
  end

  test "one made in the same second the enquiry came is found; one from a second before isn't" do
    enquiry(made_at: came + 0.4)
    earlier = refund_at(came - 1.second, 1000)
    made = refund_at(came, 3000)
    hear
    assert_equal [ made ], offered
    assert_equal "Tick each refund that was made for the bank's enquiry.", refused { record(earlier) }
    assert_equal 0, off
  end

  test "a part, and then the rest: each comes off once" do
    enquiry
    part = refund_at(came + 1.minute, 3000)
    hear
    record(part)
    assert_equal 3000, off
    assert_match(/\AS\$30 is recorded already, and HiCoach finds no other refund/, refused { record(part) })
    rest = refund_at(heard + 1.hour, 5000)
    assert_equal [ rest ], offered
    record(rest)
    assert_equal [ 8000, 8000 ], [ off, dispute.refunded_cents ]
  end

  test "Airwallex gives no time: only refunds made since HiCoach heard of it are found, as before" do
    enquiry(made_at: nil)
    refund_at(came + 1.minute, 3000)
    hear
    assert_match(/\AHiCoach finds no refund of this payment at Airwallex since the enquiry came/, refused { offered })
    later = refund_at(heard + 1.minute, 5000)
    assert_equal [ later ], offered
  end

  test "a time later than when HiCoach heard of it leaves nothing out" do
    enquiry(made_at: heard + 1.hour)
    hear
    made = refund_at(heard + 1.minute)
    assert_equal [ made ], offered
  end

  test "a refund HiCoach sent itself between the two times is never offered, nor taken when it is sent in" do
    enquiry
    travel_to(came + 1.minute)
    Disagreements::Write.new(@lesson.reload, user: sarah, side: "student", text: "It ended early.", now: Time.current).call
    disagreement = @lesson.reload.disagreement
    choice = Disagreements::Decide.choices(disagreement, now: Time.current).find { |label, _| label.start_with?("Give back 15 min") }.last
    Disagreements::Decide.new(disagreement, choice: choice, decision: "It ended early.", by: @staff, now: Time.current).call
    CardRefundsJob.perform_now
    @bank.refund_becomes(CardRefund.sole.airwallex_id, "SETTLED")
    CardRefundsJob.perform_now
    own = CardRefund.sole
    assert_equal [ "done", 2000 ], [ own.status, off ]
    hear
    refused { offered }
    refused { record(own.airwallex_id) }
    assert_equal 2000, off

    made = refund_at(heard + 1.minute, 6000)
    assert_equal [ made ], offered
    record(own.airwallex_id, made)
    assert_equal [ 6000, 8000 ], [ dispute.refunded_cents, off ]
  end

  test "a refund staff said who pays for when they decided the report is never offered" do
    enquiry
    made = refund_at(came + 1.minute, 2000)
    Disagreements::Write.new(@lesson.reload, user: sarah, side: "student", text: "It ended early.", now: Time.current).call
    disagreement = @lesson.reload.disagreement
    disagreement.update!(by_hand_cents: 2000, by_hand_refund_ids: [ made ], outcome: "charged", decided_at: Time.current, decided_by: @staff, decision: "Paid by hand.")
    hear
    assert_match(/\AS\$20 went back at Airwallex, and staff said who pays it/, refused { offered })
    assert_equal 0, dispute.refunded_cents
  end

  test "a refund recorded for another enquiry about the same payment isn't offered for this one" do
    enquiry(4000)
    enquiry(4000, id: "dst_2")
    first = refund_at(came + 1.minute, 4000)
    second = refund_at(came + 2.minutes, 4000)
    hear
    hear("dst_2")
    record(first)
    assert_equal [ second ], offered("dst_2")
    refused { record(first, id: "dst_2") }
    record(second, id: "dst_2")
    assert_equal [ 4000, 4000, 8000 ], [ dispute.refunded_cents, dispute("dst_2").refunded_cents, off ]
  end
end
