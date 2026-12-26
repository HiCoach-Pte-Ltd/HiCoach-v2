require "test_helper"
require "support/no_fee_below_zero"

# Joshua, M141: Airwallex took the money for a place in a class still ahead, where it was only to hold
# it. It pays for that place, and what the class doesn't cost goes back to the card when it ends. Sums worked by hand:
# S$80 alone and S$50 each for two, HiCoach's fee 3.6% rounded up and S$1.
class PaymentsClassTakenEarlyTest < ActiveSupport::TestCase
  include NoFeeBelowZero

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
  # The largest first: the clock stands still here, so what is saved one after the other can have the same created_at.
  def earnings = daniel.coach_earnings.where(group_class_place: @place).order(amount_cents: :desc).pluck(:source, :amount_cents)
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

  # M127: all of the first payment for the place went back to her card, once (Payments::PlaceMoneyBack).
  def assert_all_back(paid = payment)
    2.times { jobs }
    assert_equal [ "returned", 8000, [ [ 8000, "sent" ] ] ], [ paid.reload.status, paid.charged_cents, paid.card_refunds.pluck(:amount_cents, :status) ]
    assert_equal [ [ paid.intent_id, 8000 ] ], @bank.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
    assert_empty LeftOverPayment.open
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

  test "staff read the S$80 once, before the class and after it, and Sarah's Payments calls it a class" do
    taken
    staff = -> { Admin::ClassPlaceMoney.new(GroupClassPlace.find(@place.id)).lines.map { [ _1.label, _1.value ] } }
    before = [ "Taken from the card before the class", "S$80" ]
    assert_equal [ before ], staff.call
    assert_match(/, taken before the class\z/, Student::PaymentHistory.new(sarah).months.sole.rows.sole.lines.last)

    chloe_comes
    finish
    assert_equal [ before, [ "To go back to the card", "S$30, being sent by Airwallex" ], [ "Coach's earning", "S$47.20" ] ], staff.call
  end

  WHAT_IT_PAYS = "S$80 was already taken from your card. It pays for this class. When the class ends, what the class doesn't cost goes back to your card.".freeze

  def page_lines(user = sarah) = GroupClasses::Page.new(GroupClass.find(@class.id), User.find(user.id), now: Time.current).taken_early_lines
  def app_lines = Student::App::ClassScreen.new(GroupClass.find(@class.id), User.find(sarah.id), now: Time.current).call[:lines]

  test "the class page says that the S$80 was taken, in the app too, until the class ends, and only to the one who paid" do
    assert_empty page_lines
    taken
    chloe_comes
    assert_equal [ [ WHAT_IT_PAYS ], 1, [] ], [ page_lines, app_lines.count(WHAT_IT_PAYS), page_lines(users(:lisa)) ]

    mira = @class.places.create!(learner: Learner.create!(name: "Mira Koh", guardian_links: [ GuardianLink.new(parent: sarah) ]), payer: sarah, status: "confirmed")
    assert_equal [ WHAT_IT_PAYS.sub("this class", "your place") ], page_lines, "Mira's place is held as usual"
    mira.destroy!

    CardDispute.create!(card_payment: payment, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000, opened_at: Time.current)
    assert_empty page_lines, "the bank has it"
    CardDispute.delete_all
    finish
    assert_empty page_lines
  end

  test "cancelled late, the page says that the S$80 taken pays for that" do
    taken
    travel_to @class.starts_at - 1.hour
    GroupClasses::Leave.new(@class.reload, sarah, learner_id: @place.learner_id, scope: "this_class", now: Time.current).call
    assert_equal [ WHAT_IT_PAYS ], page_lines
  end

  test "given up days after the S$80 was taken, Payments still has it on the day the card paid, for Sarah and for staff" do
    taken
    day = Time.current
    rows = -> { Student::PaymentHistory.new(User.find(sarah.id)).months.flat_map(&:rows).map { [ _1.day, _1.amount ] } }
    staff = -> { Admin::StudentPayments.new(User.find(sarah.id)).rows.map(&:at) }
    before = [ Copy.day(day), "S$80" ]
    assert_equal [ before ], rows.call

    travel 1.day
    @place.update!(status: "cancelled", cancelled_at: Time.current)
    jobs
    assert_includes rows.call, before
    assert_equal [ day.to_date ], staff.call.map(&:to_date)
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

  test "a holiday the coach sets for her that gives the place up doesn't say nothing is charged" do
    taken
    StudentHolidays::Set.new(daniel.user, learners: [ learners(:sarah_koh) ], coach: daniel, now: Time.current,
                                          starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 16)).call
    assert_equal "cancelled", @place.reload.status
    assert_no_match(/Nothing is charged/, Notification.find_by!(user: sarah, kind: "student_holiday_set").body)
    assert_all_back
  end

  test "the place given up in time: all of the money goes back to her card, once (M127)" do
    taken
    @place.update!(status: "cancelled", cancelled_at: Time.current)
    assert_all_back
    hear
    finish
    assert_all_back
    assert_empty earnings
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

  { "at once" => false, "once the job has sent the money back" => true }.each do |when_, job_ran|
    test "given up in time and taken again #{when_}: it is paid for anew, and the first S$80 goes back" do
      taken
      @place.update!(status: "cancelled", cancelled_at: Time.current)
      jobs if job_ran
      # As joining does (GroupClasses::Join).
      @place.update!(status: "paying")
      assert_equal "held", Payments::ClassHold.new(@place, now: Time.current).call.status
      @place.update!(status: "confirmed")
      jobs
      assert_equal [ [ "held", nil ], [ "returned", 8000 ] ], @place.card_payments.map { [ _1.status, _1.left_over_payment&.amount_cents ] }.sort_by(&:first)
      finish
      assert_equal [ [ "class_charge", 7612 ] ], earnings
      assert_equal [ 8000, 8000 ], @bank.captured.map(&:last)
      assert_all_back @place.card_payments.find_by!(status: "returned")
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
    assert_all_back @place.card_payments.find_by!(payer: sarah)
  end

  test "a class weather stopped before it began costs nothing: the money goes back too" do
    taken
    @class.update!(weather_played_minutes: 0)
    finish
    assert_all_back
    assert_empty earnings
  end

  { "comes" => {}, "cancelled late" => { status: "cancelled", late_charge_cents: 5000 } }.each do |how, change|
    test "Sarah #{how}, and another student reports that the coach didn't show up: nothing is charged while it waits, then the S$80 goes back" do
      taken
      other = chloe_comes
      @place.update!(change.merge(cancelled_at: (Time.current if change.any?)))
      report = NoShowReport.create!(group_class_place: other, reported_by: other.payer, reported_at: @class.starts_at + 20.minutes, status: "waiting")
      finish
      assert_equal [ [], "held", 0 ], [ earnings, payment.status, LeftOverPayment.count ]
      report.update!(status: "accepted")
      assert_all_back
      assert_equal [ [], true ], [ earnings, !@class.reload.settled_at.nil? ]
    end
  end

  # Airwallex's message comes only then. A place given up in time is above.
  { "rain stopped the class before it began" => ->(place) { place.group_class.update!(weather_played_minutes: 0) },
    "the coach didn't show up" => ->(place) { NoShowReport.create!(group_class_place: place, reported_by: place.payer, reported_at: Time.current, status: "accepted") },
    "the coach didn't show up, by another student's report" => lambda { |_|
      other = chloe_comes
      NoShowReport.create!(group_class_place: other, reported_by: other.payer, reported_at: Time.current, status: "accepted")
    },
    "the coach called the class off after a late cancellation" => lambda { |place|
      place.update!(status: "cancelled", cancelled_at: Time.current, late_charge_cents: 5000)
      place.group_class.update!(status: "cancelled")
    } }.each do |how, story|
    test "#{how}, so there is nothing to pay: money heard of after that goes back, and nobody reads that it pays" do
      intent = approval.start.fetch(:intent_id)
      @bank.intent_becomes(intent, "SUCCEEDED")
      @bank.captured << [ intent, 8000 ]
      instance_exec(@place, &story)
      hear
      assert_equal [ "needs_action", nil, 8000 ], [ payment.status, payment.taken_early_at, payment.left_over_payment&.amount_cents ]
      assert_no_match(/It pays for this class/, approval.nothing_line)
      finish
      assert_all_back
      assert_empty earnings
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
    assert_equal "S$50 of it off the coach's wallet; S$30 comes from what HiCoach still held of this payment, so don't give that back again",
                 Payments::Chargeback.note(CardDispute.sole)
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

  def bank_takes(cents, status, id: "dst_1")
    travel 1.hour
    @bank.dispute_becomes(id, intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
    capture_error_reports(Payments::Chargeback::CameBack) { Payments::Chargeback.new(id, now: Time.current).call }
  end
  def told_daniel = Notification.where(user: daniel.user, kind: %w[lesson_charge_disputed lesson_dispute_returned]).order(:created_at).map { [ _1.kind, *_1.data.values_at("amount_cents", "covered") ] }

  test "the S$30 was on its way when the bank took S$30, and then it fails: HiCoach has it again, so the coach gets his S$30 back and is told, once" do
    taken_for_two
    finish
    refund = payment.card_refunds.sole
    assert_equal "sent", refund.status
    bank_takes(3000, "REQUIRES_RESPONSE")
    bank_takes(3000, "LOST")
    assert_equal 1720, earnings.sum(&:last)

    travel 1.day
    @bank.refund_becomes(refund.airwallex_id, "FAILED", failure_reason: "The card is closed")
    2.times { CardRefundsJob.perform_now }
    assert_equal "The bank gave Sarah S$30 of this payment back, so the S$30 isn't sent any more.", Payments::Chargeback.why_no_refund(refund.reload)
    assert_equal 4720, earnings.sum(&:last)
    assert_equal [ [ "lesson_charge_disputed", 3000, nil ], [ "lesson_dispute_returned", 3000, true ] ], told_daniel
    said = Push::Words.for(Notification.where(kind: "lesson_dispute_returned").sole)
    assert_equal "Sarah's bank took this payment back, but S$30 of it comes from HiCoach and not from you. That is back in your wallet.", said.body
  end

  test "the S$30 that seemed to have failed went through after all while the bank has S$30: it comes off the coach, as when it had gone first" do
    taken_for_two
    travel_to @class.ends_at + 1.minute
    @bank.lose_answer = true
    2.times { ClassPaymentsJob.perform_now }
    CardRefundsJob.perform_now
    refund = payment.card_refunds.sole
    refund.update!(status: "failed", failure_reason: "No answer")
    @bank.lose_answer = false
    bank_takes(3000, "REQUIRES_RESPONSE")
    assert_equal 4720, earnings.sum(&:last)
    Payments::SendRefund.new(refund).look_for_it
    assert_equal [ "sent", 1720 ], [ refund.reload.status, earnings.sum(&:last) ]
  end

  test "S$30 the bank gave back is hers again while the bank has S$30 of another dispute: that comes from it, and the coach gets his back" do
    taken_for_two
    bank_takes(3000, "REQUIRES_RESPONSE")
    finish
    bank_takes(3000, "LOST")
    assert_equal 4720, earnings.sum(&:last)
    travel 1.day
    Payments::SendRefund.by_hand!(payment.card_refunds.sole, note: "The bank gave it back", hicoach_paid_cents: 0, by: approver, now: Time.current)
    bank_takes(3000, "LOST", id: "dst_2")
    assert_equal 1720, earnings.sum(&:last)

    bank_takes(3000, "WON")
    assert_equal 4720, earnings.sum(&:last)
    assert_equal [ [ "lesson_charge_disputed", 3000, nil ], [ "lesson_dispute_returned", 3000, true ] ], told_daniel
    refund = CardRefund.waiting_for_staff.sole
    assert_equal "The bank gave Sarah S$30 of this payment back, so the S$30 isn't sent any more.", Payments::Chargeback.why_no_refund(refund)
    bank_takes(3000, "WON", id: "dst_2")
    assert_equal [ 4720, nil ], [ earnings.sum(&:last), Payments::Chargeback.why_no_refund(refund.reload) ]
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
      Payments::SendRefund.by_hand!(payment.card_refunds.sole, note: "Checked at Airwallex", hicoach_paid_cents: 3000 - refunds.first, by: approver, now: Time.current)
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
    Payments::SendRefund.by_hand!(payment.card_refunds.sole, note: "S$15 by PayNow", hicoach_paid_cents: 1500, by: approver, now: Time.current)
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

  # Nobody heard the bank until the class was over (the jobs stood still, or she had its screen open), so S$50 is owed.
  # Then she approves the S$80 it still asks for.
  def approved_after
    chloe_comes
    intent = approval.start.fetch(:intent_id)
    travel_to @class.ends_at + 1.minute
    ClassPaymentsJob.perform_now
    assert_equal 5000, owed.amount_cents
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.captured << [ intent, 8000 ]
  end

  def owed = UnpaidCharge.find_by!(group_class_place: @place)

  test "approved only after the class: S$50 pays what she owes, the coach gets S$47.20 and S$30 goes back by itself, once (M226)" do
    approved_after
    2.times { hear }
    2.times { CardRefundsJob.perform_now }
    assert owed.paid?
    assert_equal [ "charged", 8000 ], [ payment.status, payment.charged_cents ]
    assert_equal [ [ "class_charge", 4720 ] ], earnings
    assert_equal [ [ 3000, "sent" ] ], payment.card_refunds.pluck(:amount_cents, :status)
    assert_equal [ [ payment.intent_id, 3000 ] ], @bank.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
    assert_empty LeftOverPayment.all
    assert_equal "S$80, S$30 going back", Student::PaymentLine.new(GroupClassPlace.find(@place.id), sarah).short
  end

  test "approved after the class when HiCoach has paid the coach already: the coach gets no more, and S$30 still goes back" do
    approved_after
    owed.update!(covered_at: Time.current)
    hear
    assert_empty earnings
    assert_equal [ 3000 ], payment.card_refunds.pluck(:amount_cents)
  end

  test "approved after the class, and her bank takes the S$80 back: S$50 comes off the coach, and the S$30 isn't sent on top" do
    approved_after
    hear
    bank_says("CHARGEBACK", "LOST")
    2.times { CardRefundsJob.perform_now }
    assert_equal [ [ "class_charge", 4720 ], [ "chargeback", -5000 ] ], earnings
    assert_empty @bank.refunds
  end

  # What the bank takes => what the coach has. The S$30 above the S$50 she owed is still with HiCoach (M148 and M226).
  { 3000 => 4720, 5000 => 2720, 8000 => -280 }.each do |takes, left|
    test "approved after the class, and the bank takes #{takes} cents before the S$30 went back: that comes from the S$30 first" do
      approved_after
      hear
      bank_takes(takes, "REQUIRES_RESPONSE")
      2.times { CardRefundsJob.perform_now }
      assert_equal left, earnings.sum(&:last)
      assert_empty @bank.refunds
      bank_takes(takes, "WON")
      assert_equal [ 4720, 3000 ], [ earnings.sum(&:last), CardRefund.waiting_for_staff.sum(:amount_cents) ]
    end
  end

  # HiCoach hears of the S$80 only while the bank has it: it is on staff's list, and she still owes S$50.
  def disputed_first
    approved_after
    bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
    hear
    assert_equal [ false, 8000 ], [ owed.paid?, LeftOverPayment.open.sole.amount_cents ]
  end

  test "disputed before HiCoach heard of it, and won: S$50 is paid, S$30 goes back, and staff aren't asked to give back the S$80 too" do
    disputed_first
    bank_says("CHARGEBACK", "WON")
    2.times { hear }
    2.times { CardRefundsJob.perform_now }
    assert owed.paid?
    assert_empty LeftOverPayment.all
    assert_equal [ [ "class_charge", 4720 ] ], earnings
    assert_equal [ 3000 ], @bank.refunds.values.map { _1[:amount_cents] }
  end

  test "asked about first, and staff have settled the S$80 by hand: it pays for nothing, and nothing goes back on top" do
    approved_after
    bank_says("RFI", "REQUIRES_RESPONSE")
    hear
    LeftOverPayment.open.sole.update!(settled_at: Time.current)
    bank_says("RFI", "WON")
    hear
    2.times { CardRefundsJob.perform_now }
    assert_equal [ false, true ], [ owed.paid?, LeftOverPayment.sole.settled? ]
    assert_empty earnings
    assert_empty @bank.refunds
  end

  # Staff can only mark it then, when the bank has all of it, and give her nothing. So what comes back is hers (M148).
  test "disputed first and lost, staff mark the S$80 as settled as they read, and it is won after all: S$50 is paid and S$30 goes back, once" do
    disputed_first
    assert_match(/Settle it once the dispute is over/, LeftOverPayment.sole.why_not_settle)
    bank_says("CHARGEBACK", "LOST")
    left = LeftOverPayment.sole
    assert_equal [ nil, "The bank gave Sarah S$80 of this payment back (see Disputes), so nothing is left to give back. Mark it settled" ], [ left.why_not_settle, left.bank_note ]
    travel 1.hour
    assert left.settle(by: approver)
    capture_error_reports(Payments::Chargeback::CameBack) { bank_says("CHARGEBACK", "WON") }
    2.times { hear }
    2.times { CardRefundsJob.perform_now }
    assert owed.paid?
    assert_equal [ [ "class_charge", 4720 ] ], earnings
    assert_equal [ 3000 ], @bank.refunds.values.map { _1[:amount_cents] }
    assert_empty LeftOverPayment.all
  end

  # The bank only asks, HiCoach accepts and makes the refund in Airwallex's web app (Chargeback#record_refund).
  test "HiCoach refunds all S$80 for the bank's enquiry before the class: it is recorded once the class is charged, and the coach bears S$50" do
    taken_for_two
    bank_says("RFI", "ACCEPTED")
    travel 1.minute
    @bank.refund_in_web_app(payment.intent_id, 8000)
    assert_equal "S$80 was taken before the class, and Daniel hasn't earned it yet. Record the refund once the class on Wed 16 Dec, 8:00 am is over and charged. " \
                 "If there is nothing to pay for the place, the money is on the Unpaid page: don't give it back a second time.",
                 Payments::Chargeback.not_yet(CardDispute.sole)

    finish
    travel 31.minutes
    jobs
    made = @bank.refunds_of(payment.intent_id).sole.refund.id
    staff = User.create!(name: "Staff", email: "payouts@hicoach.app")
    StaffMember.create!(email: staff.email, user: staff, approves_payouts: true)
    Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: staff)
    assert_equal [ [ "class_charge", 4720 ], [ "chargeback", -5000 ] ], earnings
    assert_equal [ 8000, 3000 ], CardDispute.sole.values_at(:refunded_cents, :stood_in_cents)
    assert_equal "Sarah already got all of this payment back, so the S$30 isn't sent any more.", Payments::Chargeback.why_no_refund(payment.card_refunds.sole)
  end

  # The card is held for S$80 as usual, and the class costs S$50.
  def held_for_two
    chloe_comes
    ClassPaymentsJob.perform_now
    assert_equal [ "held", 8000, nil, nil ], payment.values_at(:status, :amount_cents, :charged_cents, :taken_early_at)
  end

  # Airwallex takes all that it was to hold, and its message never comes.
  def all_taken_unheard
    held_for_two
    @bank.intent_becomes(payment.intent_id, "SUCCEEDED")
    @bank.captured << [ payment.intent_id, 8000 ]
  end

  test "S$80 was held, and Airwallex took all of it without HiCoach hearing: the coach gets S$47.20 and S$30 goes back, once" do
    all_taken_unheard
    finish
    2.times { jobs }
    assert_equal [ [ "class_charge", 4720 ] ], earnings
    assert_equal [ "charged", 8000 ], payment.values_at(:status, :charged_cents)
    assert_equal [ [ payment.intent_id, 3000 ] ], @bank.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
    assert_equal "S$80, S$30 going back", Student::PaymentLine.new(GroupClassPlace.find(@place.id), sarah).short
    assert_empty LeftOverPayment.all
  end

  test "S$80 was held, and only HiCoach's own try took S$50, its answer lost: nothing goes back" do
    held_for_two
    travel_to @class.ends_at + 1.minute
    @bank.lose_answer = true
    ClassPaymentsJob.perform_now
    @bank.lose_answer = false
    assert_equal [ "held", 5000 ], payment.values_at(:status, :charged_cents)
    2.times { jobs }
    assert_equal [ [ "class_charge", 4720 ] ], earnings
    assert_equal [ "charged", 5000 ], payment.values_at(:status, :charged_cents)
    assert_equal [ 0, 0 ], [ CardRefund.count, LeftOverPayment.count ]
  end

  test "her bank already has the S$80 that was taken without HiCoach hearing: the S$30 isn't sent on top, and the coach carries only the S$50" do
    all_taken_unheard
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    finish
    Payments::Chargeback.new("dst_1", now: Time.current).call
    2.times { jobs }
    assert_empty @bank.refunds
    # Both of the same moment, as the clock stands still, so in either order.
    assert_equal [ [ "chargeback", -5000 ], [ "class_charge", 4720 ] ], earnings.sort
    assert_equal 3000, payment.card_refunds.sole.amount_cents
  end

  test "HiCoach had paid the coach while her account was off, and all S$80 turns out to be taken: the coach isn't paid again, S$30 goes back, once" do
    held_for_two
    travel_to @class.starts_at + 5.minutes
    sarah.update!(switched_off_at: Time.current)
    finish
    assert_equal [ [], "held" ], [ earnings, payment.status ]
    staff = User.create!(name: "Staff", email: "payouts@hicoach.app")
    StaffMember.create!(email: staff.email, user: staff, approves_payouts: true)
    SwitchedOff.cover(GroupClassPlace.find(@place.id), by: staff, now: Time.current)
    @bank.intent_becomes(payment.intent_id, "SUCCEEDED")
    @bank.captured << [ payment.intent_id, 8000 ]

    sarah.update!(switched_off_at: nil)
    2.times { jobs }
    hear
    assert_equal [ [ "class_charge", 4720 ] ], earnings, "what HiCoach paid, no more: the S$50 is HiCoach's"
    assert_equal [ "charged", 8000 ], payment.values_at(:status, :charged_cents)
    assert_equal [ 3000 ], @bank.refunds.values.map { _1[:amount_cents] }
    assert_equal [ 5000, true, nil ], @place.reload_unpaid_charge.then { [ _1.amount_cents, _1.paid?, _1.paid_to ] }
    assert_empty LeftOverPayment.all
  end
end
