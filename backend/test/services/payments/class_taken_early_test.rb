require "test_helper"

# Waits for Joshua, M141, answer A: Airwallex took the money for a place in a class still ahead, where it was only to hold
# it. It pays for that place, and what the class doesn't cost goes back to the card when it ends. Sums worked by hand:
# S$80 alone and S$50 each for two, HiCoach's fee 3.6% rounded up and S$1.
class PaymentsClassTakenEarlyTest < ActiveSupport::TestCase
  setup do
    travel_to t("2026-12-12 08:45")
    give_card(sarah)
    @bank = Payments.gateway = Payments::Fake.new
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Clinic", rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    @class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    @place = @class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def approval = Payments::ClassApproval.new(GroupClassPlace.find(@place.id), sarah, now: Time.current)
  def payment = @place.card_payments.sole
  def earnings = daniel.coach_earnings.where(group_class_place: @place).order(:created_at).pluck(:source, :amount_cents)
  def hear = Payments::Sync.new(payment, now: Time.current).call
  # A second student, who joined before payments were on.
  def chloe_comes = @class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")

  def taken
    intent = approval.start.fetch(:intent_id)
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.captured << [ intent, 8000 ] # by the bank's own screen: what can be sent back
    2.times { hear }
  end

  def jobs
    2.times { [ ClassPaymentsJob, CardRefundsJob ].each(&:perform_now) }
  end

  def finish
    travel_to @class.ends_at + 1.minute
    jobs
  end

  test "S$80 taken for a class that costs S$50: the place stays, the coach gets S$47.20 and S$30 goes back to the card, once" do
    taken
    chloe_comes
    assert_equal [ "held", 8000, nil ], [ payment.status, payment.charged_cents, payment.left_over_payment ]
    assert_equal "S$80 was already taken from your card. It pays for this class. When the class ends, what the class doesn't cost goes back to your card.",
                 approval.nothing_line
    travel_to Payments::ClassHold.deadline(@class) + 1.minute
    jobs
    assert_equal "confirmed", @place.reload.status
    assert_empty earnings

    finish
    assert_equal [ [ "class_charge", 4720 ] ], earnings
    assert_equal [ "charged", 8000 ], [ payment.status, payment.charged_cents ]
    assert_equal [ [ 3000, "sent" ] ], payment.card_refunds.pluck(:amount_cents, :status)
    assert_equal "S$80, S$30 going back", Student::PaymentLine.new(GroupClassPlace.find(@place.id), sarah).short
    assert_empty @bank.held
    assert_equal [ 8000 ], @bank.captured.map(&:last)
    assert_empty LeftOverPayment.all
    assert_nil UnpaidCharge.find_by(group_class_place: @place)
  end

  test "Approve pressed again before HiCoach has heard of the S$80: no second screen opens, and it pays for the place" do
    @bank.intent_becomes(approval.start.fetch(:intent_id), "SUCCEEDED")
    told = assert_raises(Payments::Approval::Approved) { approval.start(shown_cents: 8000) }
    assert_equal [ payment, "held", 8000 ], [ told.payment, payment.status, payment.charged_cents ]
    assert_equal "S$80 was already taken from your card. It pays for this class. When the class ends, what the class doesn't cost goes back to your card.",
                 told.message
    finish
    assert_equal [ [ "class_charge", 7612 ] ], earnings
    assert_empty LeftOverPayment.all
  end

  test "S$80 taken and nobody else comes: all of it is the price, the coach gets S$76.12 and nothing goes back" do
    taken
    finish
    assert_equal [ [ "class_charge", 7612 ] ], earnings
    assert_empty CardRefund.all
  end

  test "the place given up in time, or the class cancelled: nothing changes from today, the money is on staff's list (M127)" do
    taken
    @place.update!(status: "cancelled", cancelled_at: Time.current)
    jobs
    assert_equal [ 8000, "nothing was owed for it: the money was only to be held" ], payment.left_over_payment.then { [ _1.amount_cents, _1.why ] }
    assert_equal [ "needs_action", nil, nil ], [ payment.status, payment.charged_cents, payment.taken_early_at ]
    hear
    finish
    assert_empty earnings
    assert_empty CardRefund.all
    assert_equal 1, LeftOverPayment.count
  end

  test "the place becomes another payer's: the money doesn't pay for it, and staff have it" do
    taken
    @place.update!(payer: users(:lisa))
    jobs
    assert_equal [ "needs_action", nil, nil ], payment.values_at(:status, :charged_cents, :taken_early_at)
    assert_equal [ [ 8000, LeftOverPayment::ONLY_HELD, nil ] ], LeftOverPayment.pluck(:amount_cents, :why, :settled_at)
    finish
    assert_empty earnings
  end

  { "at once" => false, "once the job has given the money to staff" => true }.each do |when_, job_ran|
    test "given up in time and taken again #{when_}: it is paid for anew, and the first S$80 is staff's" do
      taken
      @place.update!(status: "cancelled", cancelled_at: Time.current)
      jobs if job_ran
      # As joining does (GroupClasses::Join).
      @place.update!(status: "paying")
      assert_equal "held", Payments::ClassHold.new(@place, now: Time.current).call.status
      @place.update!(status: "confirmed")
      jobs
      assert_equal [ [ "held", nil ], [ "released", 8000 ] ], @place.card_payments.map { [ _1.status, _1.left_over_payment&.amount_cents ] }.sort_by(&:first)
      finish
      assert_equal [ [ "class_charge", 7612 ] ], earnings
      assert_equal [ 8000, 8000 ], @bank.captured.map(&:last)
      assert_empty CardRefund.all
      assert_equal [ 8000 ], LeftOverPayment.open.pluck(:amount_cents)
    end
  end

  test "given up late and taken again: the S$80 it was still to be paid from pays for the place" do
    chloe_comes
    taken
    @place.update!(status: "cancelled", cancelled_at: Time.current, late_charge_cents: 5000)
    @place.update!(status: "paying")
    @place.update!(status: "confirmed")
    finish
    assert_equal [ [ "class_charge", 4720 ] ], earnings
    assert_equal [ 8000, [ 3000 ] ], [ @bank.captured.sum(&:last), payment.card_refunds.pluck(:amount_cents) ]
    assert_empty LeftOverPayment.all
  end

  test "the place becomes another payer's, whose card works: their own card is held at the first run, and the place stays" do
    taken
    give_card(users(:lisa))
    @place.update!(payer: users(:lisa))
    assert_equal "held", Payments::ClassHold.new(@place, now: Time.current).call.status
    travel_to Payments::ClassHold.deadline(@class) + 1.minute
    jobs
    assert_equal [ "confirmed", 1 ], [ @place.reload.status, @bank.held.size ]
    assert_equal [ [ sarah, 8000 ] ], LeftOverPayment.open.map { [ _1.card_payment.payer, _1.amount_cents ] }
  end

  test "a class weather stopped before it began costs nothing: the money is on staff's list too" do
    taken
    @class.update!(weather_played_minutes: 0)
    finish
    assert_empty earnings
    assert_empty CardRefund.all
    assert_equal 8000, payment.left_over_payment.amount_cents
  end

  # Airwallex's message comes only then. A place given up in time is above.
  { "rain stopped the class before it began" => ->(place) { place.group_class.update!(weather_played_minutes: 0) },
    "the coach didn't show up" => ->(place) { NoShowReport.create!(group_class_place: place, reported_by: place.payer, reported_at: Time.current, status: "accepted") },
    "the coach called the class off after a late cancellation" => lambda { |place|
      place.update!(status: "cancelled", cancelled_at: Time.current, late_charge_cents: 5000)
      place.group_class.update!(status: "cancelled")
    } }.each do |how, story|
    test "#{how}, so there is nothing to pay: money heard of after that is staff's at once, and nobody reads that it pays" do
      intent = approval.start.fetch(:intent_id)
      @bank.intent_becomes(intent, "SUCCEEDED")
      instance_exec(@place, &story)
      hear
      assert_equal [ "needs_action", nil, 8000 ], [ payment.status, payment.taken_early_at, payment.left_over_payment&.amount_cents ]
      assert_no_match(/It pays for this class/, approval.nothing_line)
      finish
      assert_equal [ [], 0, [ 8000 ] ], [ earnings, CardRefund.count, LeftOverPayment.open.pluck(:amount_cents) ]
    end
  end

  test "a place cancelled late is charged from the money, and the rest goes back" do
    chloe_comes
    taken
    @place.update!(status: "cancelled", cancelled_at: Time.current, late_charge_cents: 5000)
    finish
    assert_equal [ [ "class_charge", 4720 ] ], earnings
    assert_equal [ 3000 ], payment.card_refunds.pluck(:amount_cents)
  end

  test "her bank takes S$80 back after the class: the coach gives back the S$50 he was paid on, no more" do
    taken
    chloe_comes
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_empty earnings

    finish
    Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_equal [ [ "class_charge", 4720 ], [ "chargeback", -5000 ] ], earnings
  end

  def approver = StaffMember.find_or_create_by!(email: "nina@hicoach.app") { _1.assign_attributes(user: users(:nina), approves_payouts: true) }.user

  # Chloe comes too, so the class costs S$50 and S$30 of the S$80 is to go back.
  def taken_for_two
    chloe_comes
    taken
  end

  def bank_says(stage, status)
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: 8000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
  end

  test "her bank took all S$80 back before the class: the S$30 isn't sent on top of it, and the coach bears S$50" do
    taken_for_two
    bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
    finish
    assert_empty @bank.refunds
    bank_says("CHARGEBACK", "LOST")
    jobs
    assert_equal [ [ "class_charge", 4720 ], [ "chargeback", -5000 ] ], earnings
    assert_empty @bank.refunds
    refund = payment.card_refunds.sole
    assert_equal [ 3000, "failed" ], [ refund.amount_cents, refund.status ]
    assert_equal "The bank gave Sarah S$80 of this payment back, so the S$30 isn't sent any more.", Payments::Chargeback.why_no_refund(refund)
  end

  test "the dispute is won after the class: the coach has his money again, and staff can send the S$30" do
    taken_for_two
    bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
    finish
    bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
    bank_says("CHARGEBACK", "WON")
    assert_equal 4720, earnings.sum(&:last)
    assert_nil Payments::Chargeback.why_no_refund(payment.card_refunds.sole)
  end

  # M148: the S$30 the class didn't cost is still with HiCoach, as the bank asks about the payment when it is to go back.
  # What the bank then takes back, and what the coach is left with of his S$47.20.
  { 3000 => 4720, 5000 => 2720, 8000 => -280 }.each do |takes, left|
    test "the bank takes #{takes} cents of the S$80 back: the S$30 HiCoach holds pays first" do
      taken_for_two
      part = ->(stage, status) do
        @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: takes)
        Payments::Chargeback.new("dst_1", now: Time.current).call
      end
      part.("RFI", "REQUIRES_RESPONSE")
      finish
      assert_equal "failed", payment.card_refunds.sole.status
      dispute = part.("CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal left, earnings.sum(&:last)
      assert_match "S$30 comes from what HiCoach still held of this payment, so don't give that back again", Payments::Chargeback.note(dispute.reload)
      assert_no_match(/HiCoach bears|refund that didn't go through/, Payments::Chargeback.note(dispute))
      part.("CHARGEBACK", "LOST")
      assert_equal left, earnings.sum(&:last)
      assert_equal "The bank gave Sarah S$#{takes / 100} of this payment back, so the S$30 isn't sent any more.", Payments::Chargeback.why_no_refund(payment.card_refunds.sole)

      part.("CHARGEBACK", "WON")
      assert_equal 4720, earnings.sum(&:last)
      assert_nil Payments::Chargeback.why_no_refund(payment.card_refunds.sole)
    end
  end

  # Staff mark the S$30 as settled when the bank has it, or part of it, and the dispute is won after that. gives: what they
  # gave her at Airwallex, if they gave the part the bank hadn't taken.
  [ [ 8000, 0, [ 3000 ] ], [ 5000, 0, [ 3000 ] ], [ 3000, 0, [ 3000 ] ], [ 1000, 2000, [ 1000, 2000 ] ], [ 1000, 0, [ 1000, 2000 ] ] ].each do |takes, gives, refunds|
    test "the bank took #{takes} cents, staff gave #{gives} and marked the S$30, and the dispute is won after all: what the bank had is the student's again, once" do
      taken_for_two
      part = ->(status) do
        travel 1.hour
        @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: takes)
        capture_error_reports(Payments::Chargeback::CameBack) { Payments::Chargeback.new("dst_1", now: Time.current).call }.map { _1.error.message }
      end
      part.("REQUIRES_RESPONSE")
      finish
      assert_empty part.("LOST")
      travel 1.day
      @bank.refund_in_web_app(payment.intent_id, gives) if gives.positive?
      Payments::SendRefund.by_hand!(payment.card_refunds.sole, note: "Checked at Airwallex", by: approver, now: Time.current)
      back = refunds.first
      assert_match(/\A#{Regexp.escape(Copy.money(back))} came back from the bank/, part.("WON").sole)
      assert_empty part.("WON")
      assert_equal 4720, earnings.sum(&:last)

      again = CardRefund.waiting_for_staff.sole
      assert_equal [ back, refunds.sort ], [ again.amount_cents, payment.reload.card_refunds.pluck(:amount_cents).sort ]
      assert_equal 1, payment.card_refunds.map(&:created_at).uniq.size, "it was decided when the class was charged"
      assert_equal "#{Copy.money(back)} came back from the bank after staff had marked S$30 as settled (\"Checked at Airwallex\"). " \
                   "It is the student's, unless they got it already", again.failure_reason
      Payments::SendRefund.again!(again, by: approver)
      2.times { CardRefundsJob.perform_now }
      assert_equal [ back, *([ gives ] if gives.positive?) ].sort, @bank.refunds.values.map { _1[:amount_cents] }.sort
      assert_empty CardRefund.waiting_for_staff
    end
  end

  test "two disputes have S$10 and S$5 of the S$30, staff give her the other S$15, and both are won, one after the other: S$15 is hers, not more" do
    taken_for_two
    bank = ->(id, status, cents) do
      travel 1.hour
      @bank.dispute_becomes(id, intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
      Payments::Chargeback.new(id, now: Time.current).call
    end
    bank.("dst_1", "REQUIRES_RESPONSE", 1000)
    finish
    bank.("dst_1", "LOST", 1000)
    bank.("dst_2", "LOST", 500)
    travel 1.day
    Payments::SendRefund.by_hand!(payment.card_refunds.sole, note: "S$15 by PayNow", by: approver, now: Time.current)
    bank.("dst_2", "WON", 500)
    waiting = -> { CardRefund.waiting_for_staff.pluck(:amount_cents) }
    assert_equal [ 1500 ], waiting.call
    assert_match(/S\$5 of the S\$15 is still Sarah's/, Payments::Chargeback.why_no_refund(CardRefund.waiting_for_staff.sole))
    bank.("dst_1", "WON", 1000)
    assert_equal [ [ 1500 ], 4720 ], [ waiting.call, earnings.sum(&:last) ]
  end

  test "the bank only asked, staff gave the S$30 back by hand, and then the bank took S$30: the coach pays" do
    taken_for_two
    bank = ->(stage, status) do
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: 3000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
    bank.("RFI", "CHALLENGED")
    finish
    travel 1.day
    payment.card_refunds.sole.update!(settled_at: Time.current, settled_by: users(:nina), settled_note: "PayNow")
    travel 1.day
    bank.("CHARGEBACK", "REQUIRES_RESPONSE")
    assert_equal 1720, earnings.sum(&:last)
  end

  test "the S$30 went back to the card before the bank takes S$30: HiCoach holds nothing, so it is the coach's as before" do
    taken_for_two
    finish
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 3000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_equal 1720, earnings.sum(&:last)
  end
end
