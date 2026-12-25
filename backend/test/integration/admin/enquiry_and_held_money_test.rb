require "test_helper"
require_relative "admin_test_helper"

# M250 as staff read it: HiCoach refunds some of a payment for the bank's enquiry while it still holds some of it.
class AdminEnquiryAndHeldMoneyTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup do
    travel_to t("2026-12-12 08:45")
    @bank = Payments.gateway = Payments::Fake.new
    card = give_card(sarah)
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"), coach_profile: daniel, status: "completed")
    @payment = CardPayment.create!(lesson: lesson, payer: sarah, payment_card: card, status: "charged", amount_cents: 9000, charged_cents: 9000,
                                   intent_id: "int_1", settled_at: t("2026-12-10 11:05"))
    @bank.captured << [ "int_1", 9000 ]
    CoachEarning.create!(coach_profile: daniel, lesson: lesson, source: "lesson_charge", amount_cents: 7612, earned_at: t("2026-12-10 11:05"))
    @bank.dispute_becomes("dst_1", intent_id: "int_1", stage: "RFI", status: "ACCEPTED", amount_cents: 9000)
    @before = wallet
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def wallet = Coach::Wallet.available_cents(daniel, Time.current)
  def dispute = CardDispute.find_by!(airwallex_id: "dst_1")

  def reads(path)
    get path
    assert_response :ok
    response.parsed_body.at_css("main").text.squish
  end

  # Records the refund as staff do, and returns what the page before it says.
  def record(cents)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    travel 31.minutes
    made = @bank.refund_in_web_app("int_1", cents)
    travel 1.minute
    sign_in_approver
    said = reads("/admin/disputes/#{dispute.id}/refunds")
    2.times { post "/admin/disputes/#{dispute.id}/record_refund", params: { refund_ids: [ made ] } }
    assert_equal cents, dispute.refunded_cents, "pressed twice, recorded once"
    said
  end

  test "S$10 left over for staff: S$40 refunded for the enquiry takes S$30 off the coach, and every page says that the S$10 is part of it" do
    LeftOverPayment.create!(card_payment: @payment, amount_cents: 1000, why: LeftOverPayment::CHANGED)
    assert_includes record(4000), "HiCoach still holds S$10 of this payment. That pays first, and only what is more comes off the wallet. Don't give that part to Sarah again."
    assert_equal @before - 3000, wallet
    assert_includes reads(admin_disputes_path), "S$30 of it off the coach's wallet; S$10 comes from what HiCoach still held of this payment, so don't give that back again"
    assert_includes reads("/admin/unpaid_lessons"), "HiCoach refunded S$10 of it for the bank's enquiry: don't give that to the student again"
    @bank.refund_in_web_app("int_1", 100)
    assert_not_includes reads("/admin/disputes/#{dispute.id}/refunds"), "HiCoach still holds"
  end

  test "S$10 that paid for nothing, given back at Airwallex and marked settled before HiCoach heard of the enquiry: staff read not to tick it" do
    left = LeftOverPayment.create!(card_payment: @payment, amount_cents: 1000, why: LeftOverPayment::CHANGED)
    made = @bank.refund_in_web_app("int_1", 1000)
    travel 3.minutes
    Payments::Chargeback.new("dst_1", now: Time.current).call
    sign_in_approver
    warning = "S$10 of this payment paid for nothing and was settled by hand. It was never on the wallet. Don't tick the refund that settled it, if it is here."
    said = reads("/admin/disputes/#{dispute.id}/refunds")
    assert_includes said, made
    assert_not_includes said, "paid for nothing"
    left.settle(by: users(:nina))
    said = reads("/admin/disputes/#{dispute.id}/refunds")
    assert_includes said, made
    assert_includes said, warning
    assert_equal @before, wallet
  end

  test "the S$10 for the distance couldn't be sent back: S$5 refunded for the enquiry leaves the coach's money alone, and S$5 is still hers" do
    LeftOverPayment.create!(card_payment: @payment, amount_cents: 1000, why: LeftOverPayment::DISTANCE,
                            card_refund: @payment.card_refunds.create!(amount_cents: 1000, status: "failed", failure_reason: "Airwallex said no", airwallex_id: "rfd_1"))
    record(500)
    assert_equal @before, wallet
    assert_includes reads(admin_disagreements_path), "HiCoach refunded S$5 of this payment for the bank's enquiry, and S$5 of that is from this refund. " \
                                                     "S$5 of the S$10 is still Sarah's, so settle that by hand."
  end

  test "HiCoach made up S$30 of a refund of S$40 that then failed: only S$10 of it is off the wallet already, and S$30 comes off for the enquiry" do
    lesson = @payment.lesson
    at = Time.current
    disagreement = Disagreement.create!(lesson: lesson, side: "student", opened_by: sarah, opened_at: at, reason: "He came late.", decided_at: at, decided_by: users(:nina),
                                        outcome: "refunded", refunded_minutes: 27, refunded_cents: 4000,
                                        made_up_cents: 3000, made_up_reason: "S$10 was meant.", made_up_at: at, made_up_by: users(:nina))
    @payment.card_refunds.create!(disagreement: disagreement, amount_cents: 4000, status: "failed", failure_reason: "closed", airwallex_id: "rfd_1")
    [ [ "refund", -4000 ], [ "refund_made_up", 3000 ] ].each { |source, cents| CoachEarning.create!(coach_profile: daniel, lesson: lesson, source: source, amount_cents: cents, earned_at: at) }
    earned = -> { CoachEarning.where(lesson: lesson).sum(:amount_cents) }
    assert_equal 7612 - 1000, earned.call
    assert_includes record(4000), "HiCoach's own refund didn't go through, but S$10 of it is off the wallet already."
    assert_equal 7612 - 4000, earned.call
    assert_includes reads(admin_disputes_path), "S$30 of it off the coach's wallet"
    assert_includes reads(admin_disagreements_path), "S$40 can't be sent from here: Sarah could get it twice."
  end
end
