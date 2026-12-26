require "test_helper"
require_relative "../../integration/admin/admin_test_helper"
require "support/no_fee_below_zero"

# Airwallex's card screen took the money for a lesson still ahead, where it was only to hold it (spec, "Money taken
# early", Joshua, 23 Dec 2026): it pays for that lesson, or becomes credit with that coach.
class PaymentsTakenEarlyTest < ActiveSupport::TestCase
  include NoFeeBelowZero
  include ActiveJob::TestHelper

  START = "2026-12-17 10:00".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    @card = give_card(sarah)
    @bank = Payments.gateway = Payments::Fake.new
    @before = CoachEarning.ids
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  # What Daniel has earned since, beside the sample data's.
  def earned = daniel.coach_earnings.where.not(id: @before)
  def daniel = coach_profiles(:daniel)

  # Sarah's own lesson with Daniel at S$80 an hour, five days on.
  def lesson(starts_at: t(START), minutes: 60, **attributes)
    @lesson ||= create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + minutes.minutes, **attributes)
  end

  # Her bank approves the payment on Airwallex's screen, which takes the money. The app is closed before it says so:
  # only Airwallex's own message arrives. Returns the payment.
  def taken(country: "SG", of: lesson)
    intent = Payments::Approval.new(of, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.approve(intent, issuer_country: country)
    @bank.intent_becomes(intent, "SUCCEEDED")
    hear(intent)
  end

  def hear(intent) = Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call

  def jobs
    CardHoldsJob.perform_now
    CardChargesJob.perform_now
  end

  def finish(at: lesson.ends_at + 5.minutes)
    travel_to at
    jobs
    lesson.reload
  end

  def cancel(at: Time.current, of: lesson)
    travel_to at
    Lessons::CancelByStudent.new(sarah, of.reload, scope: "this_lesson", now: Time.current).call
    of.reload
  end

  def earnings = daniel.coach_earnings.where(lesson: lesson).pluck(:source, :amount_cents)
  def expected(cents) = lesson.fee.coach_receives_cents(cents)
  def batches = CreditBatch.where(payer: sarah).pluck(:source, :minutes, :coach_profile_id, :sport_id, :expires_on)
  def coach_reads(of: lesson) = Coach::LessonDetails.new(daniel, Lesson.find(of.id), now: Time.current).call[:payment].to_s
  def page(of: lesson) = Student::LessonPage.new(Lesson.find(of.id), sarah, now: Time.current)

  # The card was asked for nothing after the money was taken: no hold, no capture, nothing let go and nothing sent back.
  def assert_nothing_more_asked
    assert_empty @bank.held
    assert_empty @bank.captured
    assert_equal 1, lesson.card_payments.count
    assert_equal 0, CardRefund.count
  end

  # Each screen was read before the bank took the money, and said that nothing is charged.
  test "a cancel or a day off pressed on a screen from before the money was taken does nothing until the screen says so" do
    day = { starts_on: lesson.starts_at.to_date, ends_on: lesson.starts_at.to_date, now: Time.current }
    cancel = { scope: "this_lesson", now: Time.current }
    own = { learners: [ learners(:sarah_koh) ], **day }
    screens = {
      student: [ -> { Student::CancelPage.new(Lesson.find(lesson.id), **cancel).shown_cost },
                 ->(sent) { Lessons::CancelByStudent.new(sarah, Lesson.find(lesson.id), **cancel, shown_cost: sent).call } ],
      coach: [ -> { Coach::CancellationPreview.new(daniel, Lesson.find(lesson.id), reason: "other", **cancel).call[:shown] },
               ->(sent) { Lessons::CancelByCoach.new(daniel, Lesson.find(lesson.id), reason: "other", **cancel, shown: sent).call } ],
      coach_away: [ -> { Coach::HolidayPreview.new(daniel, **day).call[:shown] }, ->(sent) { Holidays::Set.new(daniel, **day, shown: sent).call } ],
      student_away: [ -> { StudentHolidays::Plan.new(sarah, **own).shown }, ->(sent) { StudentHolidays::Set.new(sarah, **own, shown: sent).call } ]
    }
    old = screens.transform_values { |read, _| read.call }
    taken

    screens.each do |screen, (read, press)|
      assert_raises(Requests::Refused, screen.to_s) { press.(old[screen]) }
      assert_equal [ "confirmed", [] ], [ lesson.reload.status, batches ], screen
      ActiveRecord::Base.transaction do
        press.(read.call)
        assert_equal "cancelled", lesson.reload.status, screen
        raise ActiveRecord::Rollback
      end
    end
  end

  # Each press sends back what its screen said, as the app and the pages do, and that reads the payments before they change.
  { "the coach cancels" => [ "confirmed", "lesson_cancelled_by_coach", lambda { |t, one, now|
      shown = Coach::CancellationPreview.new(t.daniel, one.call, reason: "other", scope: "this_lesson", now: now).call[:shown]
      Lessons::CancelByCoach.new(t.daniel, one.call, reason: "other", scope: "this_lesson", now: now, shown: shown).call } ],
    "the coach takes back a lesson link" => [ "waiting_for_student", "lesson_cancelled_by_coach", lambda { |t, one, now|
      shown = Coach::CancellationPreview.new(t.daniel, one.call, reason: nil, scope: "this_lesson", now: now).call[:shown]
      Lessons::CancelByCoach.new(t.daniel, one.call, reason: nil, scope: "this_lesson", now: now, shown: shown).call } ],
    "the coach is away" => [ "confirmed", "coach_holiday", lambda { |t, one, now|
      day = { starts_on: one.call.starts_at.to_date, ends_on: one.call.starts_at.to_date, now: now }
      Holidays::Set.new(t.daniel, **day, shown: Coach::HolidayPreview.new(t.daniel, **day).call[:shown]).call } ],
    "the coach sets days off for her" => [ "confirmed", "student_holiday_set", lambda { |t, one, now|
      day = { learners: [ one.call.learner ], coach: t.daniel, starts_on: one.call.starts_at.to_date, ends_on: one.call.starts_at.to_date, now: now }
      StudentHolidays::Set.new(t.daniel.user, **day, shown: StudentHolidays::Plan.new(t.daniel.user, **day).shown).call } ]
  }.each do |how, (status, kind, press)|
    test "#{how}, with what the screen said sent back: the notice says what became of the money" do
      taken
      lesson.update_columns(status: status)
      press.(self, -> { Lesson.find(lesson.id) }, Time.current)
      assert_equal [ "cancelled", [ 60 ] ], [ lesson.reload.status, batches.map(&:second) ]
      body = Notification.find_by!(user: sarah, kind: kind).body
      assert_match(/The S\$80 already taken from your card came back as 1 h of credit/, body)
      assert_no_match(/Nothing is charged/, body)
    end
  end

  test "a lesson whose payments were read before it is called off has them as they are after" do
    taken
    read = Lesson.find(lesson.id)
    assert_equal [ "held" ], read.card_payments.map(&:status)
    read.update!(status: "declined")
    assert_equal [ "credited" ], read.card_payments.map(&:status)
  end

  test "another parent of the child cancels, with what the screen said sent back: the one who paid reads what became of the money" do
    lisa = users(:lisa)
    [ sarah, lisa ].each { GuardianLink.find_or_create_by!(parent: _1, learner: learners(:chloe)) }
    lesson(learner: :chloe, payer: sarah)
    taken
    shown = Student::CancelPage.new(Lesson.find(lesson.id), scope: "this_lesson", now: Time.current, user: lisa).shown_cost
    Lessons::CancelByStudent.new(lisa, Lesson.find(lesson.id), scope: "this_lesson", now: Time.current, shown_cost: shown).call
    assert_includes Notification.find_by!(user: sarah, kind: "lesson_changed_by_parent").body, "The S$80 already taken from the card comes back as 1 h of credit."
    assert_no_match(/Nothing is charged/, Notification.where(lesson: lesson, user: [ sarah, lisa ]).pluck(:body).join)
  end

  test "what is left over still pays for the lesson when it gets longer again, until it goes back to the card" do
    payment = taken
    left = LeftOverPayment.record(payment, 2000, LeftOverPayment::CHANGED)
    assert_not Payments::TakenEarly.too_little?(payment.reload, lesson, now: Time.current)
    left.update!(card_refund: payment.card_refunds.create!(amount_cents: 2000))
    assert Payments::TakenEarly.too_little?(CardPayment.find(payment.id), lesson, now: Time.current)
  end

  test "the money pays for the lesson: no hold is placed, nothing more is taken, and the coach earns what a hold would have brought" do
    payment = taken
    assert_equal [ "held", 8000, Time.current ], [ payment.status, payment.charged_cents, payment.taken_early_at ]
    assert_equal "Free to cancel until Wed 16 Dec, 10:00 am. S$80 was already taken from your card. It pays for this lesson, and nothing more is taken.", page.intro
    3.times { jobs }
    assert_equal "held", payment.reload.status
    assert_empty earnings

    assert_equal "completed", finish.status
    jobs
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_equal [ [ "charged", 8000 ] ], lesson.card_payments.pluck(:status, :charged_cents)
    assert_empty batches
    assert_equal "S$80 charged to your card", page.payment_line
    assert_nothing_more_asked
  end

  test "Airwallex being out of reach when the lesson ends changes nothing: the money is here already" do
    taken
    @bank.down = true
    assert_equal "completed", finish.status
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
  end

  test "after the page on hicoach.app, it says that the money was taken, not held" do
    approval = Payments::Approval.new(lesson, sarah, now: Time.current)
    intent = approval.start.fetch(:intent_id)
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    assert_equal "Payment for Thu 17 Dec, 10:00 am approved. S$80 was already taken from your card. It pays for this lesson, " \
                 "and nothing more is taken.", approval.approved_line(approval.finish(intent))
    # Sent again: nothing is recorded twice.
    assert_equal "held", approval.finish(intent).status
    assert_nothing_more_asked
  end

  test "cancelled in time, she has the lesson's length as credit with that coach for that sport, once, for 52 weeks" do
    payment = taken
    line = Student::CancelPage.new(Lesson.find(lesson.id), scope: nil, now: Time.current, user: sarah).intro_lines.first
    assert_equal "The S$80 already taken from the card comes back as 1 h of credit.", line
    cancel(at: t("2026-12-14 09:00"))
    2.times { jobs }

    assert_equal [ [ "taken_early", 60, daniel.id, lesson.sport_id, Date.new(2027, 12, 13) ] ], batches
    assert_equal [ "credited", 8000 ], [ payment.reload.status, payment.charged_cents ]
    assert_empty earnings
    assert_match(/cancelled this lesson on Mon 14 Dec\. The S\$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel\.\z/, page.intro)
    assert_nothing_more_asked
  end

  test "a late cancellation is charged from the money already taken, and gives no credit" do
    taken
    travel_to t("2026-12-17 08:00")
    line = Student::CancelPage.new(Lesson.find(lesson.id), scope: nil, now: Time.current, user: sarah).intro_lines.first
    assert_match(/so the S\$80 already taken from the card pays for it and doesn't come back\.\z/, line)
    cancel
    2.times { jobs }
    assert_equal [ [ "cancellation_charge", expected(8000) ] ], earnings
    assert_empty batches
    assert_nothing_more_asked
  end

  test "a late cancellation with a distance charge that isn't due without a trip: the coach earns what a hold would have brought" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    assert_equal 9000, taken.charged_cents
    cancel(at: t("2026-12-17 08:00"))
    jobs
    assert_equal [ [ "cancellation_charge", expected(8000) ] ], earnings
    assert_empty batches
    assert_distance_goes_back
    # The bank then takes all of it: the coach gives back what a late cancellation brought, never the trip's part.
    @bank.dispute_becomes("dst_1", intent_id: CardPayment.last.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 9000)
    dispute = Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_equal [ [ "chargeback", -8000 ] ], earnings - [ [ "cancellation_charge", expected(8000) ] ]
    assert_match(/S\$80 of it off the coach's wallet; S\$10 of this payment was already refunded.*gets S\$100 back for the S\$90/, Payments::Chargeback.note(dispute.reload))
  end

  test "money staff gave back at Airwallex by hand counts in full beside a distance charge that HiCoach sent back itself" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    payment = taken
    cancel(at: t("2026-12-17 08:00"))
    jobs
    assert_distance_goes_back
    assert_equal 0, Payments::RefundedByHand.cents(payment.reload)
    @bank.refund_in_web_app(payment.intent_id, 3000)
    counted = Payments::RefundedByHand.cents(payment.reload)
    assert_equal 3000, counted
    back = Disagreements::GiveBack.new(Lesson.find(lesson.id), now: Time.current, by_hand_cents: counted)
    assert_equal "1 h (all of it): S$50 to Sarah's card", back.choices.first.last
  end

  test "the distance charge given back at Airwallex by hand before HiCoach sent it: it isn't sent too, and once settled it is no part of the lesson's money" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    payment = taken
    cancel(at: t("2026-12-17 08:00"))
    jobs
    # The stand-in bank gives back only what it knows it took.
    @bank.captured << [ payment.intent_id, 9000 ]
    @bank.refund_in_web_app(payment.intent_id, 1000)
    CardRefundsJob.perform_now
    refund = CardRefund.sole
    assert_equal [ 1, "failed" ], [ @bank.refunds.size, refund.status ]
    refund.update!(settled_by: users(:nina), settled_at: Time.current, settled_note: "S$10 at Airwallex")
    assert_equal 0, Payments::RefundedByHand.cents(payment.reload)
  end

  test "HiCoach refunds S$40 for the bank's enquiry while the distance charge couldn't be sent back: the S$10 pays first, and S$30 comes off the coach" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    payment = taken
    cancel(at: t("2026-12-17 08:00"))
    jobs
    @bank.captured << [ payment.intent_id, 9000 ]
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "RFI", status: "ACCEPTED", amount_cents: 9000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    CardRefundsJob.perform_now
    refund = CardRefund.sole
    assert_equal [ "failed", refund ], [ refund.status, LeftOverPayment.sole.card_refund ]
    assert_match(/HiCoach accepted the bank's enquiry.*so S\$10 can't be sent from here/, Payments::Chargeback.why_no_refund(refund))

    made = @bank.refund_in_web_app(payment.intent_id, 4000)
    StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
    travel 31.minutes
    dispute = Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: users(:nina))
    assert_equal [ 4000, 3000 ], [ dispute.reload.refunded_cents, dispute.taken_cents ]
    assert_equal "HiCoach refunded S$40 of this payment for the bank's enquiry, and S$10 of that is from this refund, so the S$10 isn't sent any more.",
                 Payments::Chargeback.why_no_refund(refund.reload)
    assert_equal "S$90 charged to your card, S$40 went back", page.payment_line
    # Staff mark it as they read: she has that S$10, so nobody pays it again and the coach's part stays.
    Payments::SendRefund.by_hand!(refund, note: "Part of the S$40", hicoach_paid_cents: 1000, by: users(:nina), now: 1.hour.from_now)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_equal [ 3000, 1 ], [ dispute.reload.taken_cents, @bank.refunds_of(payment.intent_id).size ]
  end

  # M148, for the distance charge on its way back to the card.
  { 1000 => 0, 5000 => 4000, 9000 => 8000 }.each do |takes, off|
    test "the distance charge couldn't be sent back and the bank takes #{takes} cents: #{off} cents come off the coach, and the S$10 is hers again once it is won" do
      lesson(surcharge_cents: 1000, surcharge_km: 12)
      payment = taken
      cancel(at: t("2026-12-17 08:00"))
      jobs
      @bank.captured << [ payment.intent_id, 9000 ]
      bank = ->(status) do
        travel 1.hour
        @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: takes)
        capture_error_reports(Payments::Chargeback::CameBack) { Payments::Chargeback.new("dst_1", now: Time.current).call }.size
      end
      bank.("REQUIRES_RESPONSE")
      CardRefundsJob.perform_now
      assert_equal [ 0, off ], [ bank.("LOST"), CardDispute.sole.taken_cents ]
      refund = CardRefund.sole
      assert_match(/so the S\$10 isn't sent any more/, Payments::Chargeback.why_no_refund(refund))
      note = Payments::Chargeback.note(CardDispute.sole)
      assert_includes note, "S$10 comes from what HiCoach still held of this payment, so don't give that back again"
      assert_no_match(/HiCoach bears|had given back/, note)

      travel 1.hour
      StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true)
      Payments::SendRefund.by_hand!(refund, note: "The bank gave it back", hicoach_paid_cents: 0, by: users(:lisa), now: Time.current)
      assert_equal [ 1, 0 ], [ bank.("WON"), CardDispute.sole.taken_cents ]
      Payments::SendRefund.again!(CardRefund.waiting_for_staff.sole, by: users(:lisa))
      CardRefundsJob.perform_now
      assert_equal [ 1000 ], @bank.refunds.values.map { _1[:amount_cents] }
    end
  end

  test "a late cancellation in the coach's app: the trip's part going back is no money of theirs" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    taken
    cancel(at: t("2026-12-17 08:00"))
    jobs
    late = Lesson.find(lesson.id)
    assert_nil Coach::LessonCardMoney.new(late, Lessons::Payment.new(late, now: Time.current), now: Time.current).call.note
  end

  # The money for a trip nobody made is on its way back to the card, once, and staff have nothing to settle.
  def assert_distance_goes_back(cents = 1000)
    left = LeftOverPayment.sole
    assert_equal [ cents, LeftOverPayment::DISTANCE, CardRefund.sole ], [ left.amount_cents, left.why, left.card_refund ]
    assert_empty LeftOverPayment.open
    # The stand-in bank gives back only what it knows it took.
    @bank.captured << [ left.card_payment.intent_id, left.card_payment.charged_cents ]
    2.times { CardRefundsJob.perform_now }
    assert_equal [ [ left.card_payment.intent_id, cents ] ], @bank.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
  end

  def assert_left_over(cents, why)
    assert_equal [ cents, why, false ], LeftOverPayment.sole.then { [ _1.amount_cents, _1.why, _1.settled? ] }
  end

  test "cancelled in time with a distance charge in it: credit for the lesson, and the distance charge goes back to the card" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    taken
    cancel
    jobs
    assert_equal [ [ "taken_early", 60 ] ], batches.map { _1.first(2) }
    assert_distance_goes_back
    assert_match(/The S\$90 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel, and the S\$10 distance charge in it goes back to the card\.\z/, page.intro)
    assert_equal "S$90 was taken from your card. S$80 of it is 1 h of credit with Daniel now. The S$10 distance charge in it goes back to the card.",
                 Payments::TakenEarly.credited_line(LeftOverPayment.sole.card_payment)
    assert_includes coach_reads, "S$90 charged to Sarah's card"
    assert_includes coach_reads, "It was taken before the lesson. All but S$10 came back to Sarah as credit with you. The S$10 goes back to Sarah's card."
    # The coach's share is the lesson's, not the trip's.
    assert_equal expected(8000), PackagePurchase.sole.coach_cents
  end

  test "her bank is asked about the money before she cancels: the distance charge could go back twice, so staff settle it" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    @bank.dispute_becomes("dst_1", intent_id: taken.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 9000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    cancel
    assert_left_over 1000, LeftOverPayment::DISTANCE
    assert_equal 0, CardRefund.count
    assert_match(/HiCoach is asked to settle the S\$10 distance charge in it\.\z/, page.intro)
  end

  test "her bank takes the money once it is credit: a distance charge not sent yet stays, and staff read why" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    intent = taken.intent_id
    cancel
    @bank.captured << [ intent, 9000 ]
    dispute = ->(status) do
      @bank.dispute_becomes("dst_1", intent_id: intent, stage: "CHARGEBACK", status: status, amount_cents: 9000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
    assert dispute.("REQUIRES_RESPONSE").package_purchase
    CardRefundsJob.perform_now
    assert_empty @bank.refunds
    refund = CardRefund.sole
    assert_equal [ "failed", false ], [ refund.status, Payments::Chargeback.can_settle?(refund) ]
    assert_match(/disputed this payment with the bank, so S\$10 can't be sent now/, Payments::Chargeback.why_no_refund(refund))
    dispute.("LOST")
    refund = CardRefund.sole
    assert_equal "The bank gave Sarah S$90 of this payment back, so the S$10 isn't sent any more.", Payments::Chargeback.why_no_refund(refund)
    assert Payments::Chargeback.can_settle?(refund)
    dispute.("WON")
    assert_nil Payments::Chargeback.why_no_refund(CardRefund.sole)
  end

  test "the bank takes S$45 of the S$90 twice once it is credit: that can be the same money, so staff settle the distance charge" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    intent = taken.intent_id
    cancel
    @bank.captured << [ intent, 9000 ]
    %w[dst_1 dst_2].each do |id|
      @bank.dispute_becomes(id, intent_id: intent, stage: "CHARGEBACK", status: "LOST", amount_cents: 4500)
      Payments::Chargeback.new(id, now: Time.current).call
    end
    CardRefundsJob.perform_now
    assert_equal "The bank gave Sarah S$45 of this payment back, so S$10 can't be sent from here. Settle by hand what is still Sarah's.",
                 Payments::Chargeback.why_no_refund(CardRefund.sole)
  end

  test "staff say the bank's money covers the distance charge, and the dispute about the credit is won: staff read that Sarah is still to be paid" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    intent = taken.intent_id
    cancel
    @bank.captured << [ intent, 9000 ]
    dispute = ->(status) do
      travel 1.hour
      @bank.dispute_becomes("dst_1", intent_id: intent, stage: "CHARGEBACK", status: status, amount_cents: 9000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
    dispute.("REQUIRES_RESPONSE")
    CardRefundsJob.perform_now
    dispute.("LOST")
    refund = CardRefund.sole
    assert_equal 1000, Payments::Chargeback.still_theirs_cents(refund)
    travel 1.hour
    StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true)
    Payments::SendRefund.by_hand!(refund, note: "The bank gave it back", hicoach_paid_cents: 0, by: users(:lisa), now: Time.current)
    assert_no_match(/pay Sarah/, Payments::Chargeback.note(CardDispute.sole).to_s)
    dispute.("WON")
    assert_match(/S\$10 was settled because the bank's money covered it, and the bank gave that back: pay Sarah/, Packages::Chargeback.note(CardDispute.sole))
  end

  test "booked again after the distance charge went back: the credit pays for the lesson, and the card only for the trip" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    taken
    cancel
    assert_distance_goes_back
    book_again
    2.times { jobs }
    assert_equal 60, lesson.reload.reserved_credit_minutes
    assert_equal [ 1000 ], @bank.held.map(&:last)
    finish
    assert_equal [ 9000, 1000 ], @bank.captured.map(&:last)
    assert_empty CreditBatch.where(payer: sarah).filter_map { _1.left_minutes.nonzero? }
    assert_equal 1, CardRefund.count
  end

  test "part credit, part card, and a distance charge: each part goes where it belongs" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: lesson(surcharge_cents: 1000, surcharge_km: 12).sport, source: "waiver",
                        minutes: 30, added_at: Time.current, expires_on: Date.new(2027, 6, 1))
    Credits::TopUp.call(lesson)
    assert_equal 5000, taken(of: lesson.reload).charged_cents
    cancel
    assert_equal [ [ "taken_early", 30 ], [ "waiver", 30 ] ], batches.map { _1.first(2) }.sort
    assert_distance_goes_back
    assert_equal expected(4000), PackagePurchase.sole.coach_cents
  end

  test "only the distance charge was taken, as credit paid for the lesson: no credit comes of it, and it goes back" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: lesson(surcharge_cents: 1000, surcharge_km: 12).sport, source: "waiver",
                        minutes: 60, added_at: Time.current, expires_on: Date.new(2027, 6, 1))
    Credits::TopUp.call(lesson)
    assert_equal 1000, taken(of: lesson.reload).charged_cents
    cancel
    jobs
    assert_equal [ [ "waiver", 60 ] ], batches.map { _1.first(2) }
    assert_equal 0, PackagePurchase.count
    assert_distance_goes_back
    assert_match(/The S\$10 already taken from your card doesn't come back as credit\. The S\$10 distance charge in it goes back to the card\./, page.intro)
  end

  # Due without a trip too, so the coach reads about the card.
  def trip_alone_taken
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: lesson(surcharge_cents: 1000, surcharge_km: 12, surcharge_when_no_trip: true).sport,
                        source: "waiver", minutes: 60, added_at: Time.current, expires_on: Date.new(2027, 6, 1))
    Credits::TopUp.call(lesson)
    taken(of: lesson.reload).tap { assert_equal 1000, _1.charged_cents }
  end

  test "only the distance charge was taken: the coach doesn't read that some of it came back as credit" do
    trip_alone_taken
    cancel
    assert_includes coach_reads, "It was taken before the lesson. It goes back to Sarah's card."
  end

  test "only the distance charge was taken, and her bank is asked about it: both read that staff settle it, and that they have" do
    @bank.dispute_becomes("dst_1", intent_id: trip_alone_taken.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 1000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    cancel
    assert_left_over 1000, LeftOverPayment::DISTANCE
    assert_match(/The S\$10 already taken from your card doesn't come back as credit\. HiCoach is asked to settle the S\$10 distance charge in it\./, page.intro)
    @bank.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 1000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_includes coach_reads, "It was taken before the lesson. It didn't come back to Sarah as credit. HiCoach settles the S$10 with Sarah."
    LeftOverPayment.sole.update!(settled_at: Time.current)
    assert_includes coach_reads, "It was taken before the lesson. It didn't come back to Sarah as credit. HiCoach has settled the S$10 with Sarah."
    assert_match(/doesn't come back as credit\. HiCoach has settled the S\$10 distance charge in it\. 1 credit refunded, 1 left\.\z/, page.intro)
  end

  # Her credit paid for the lesson and the card only for the trip, which nobody made: nobody earned that money.
  test "cancelled late with only the distance charge taken: what HiCoach refunded of it for the bank's enquiry is recorded, and nothing comes off Daniel" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: lesson(surcharge_cents: 1000, surcharge_km: 12).sport, source: "waiver", minutes: 60,
                        added_at: Time.current, expires_on: "2027-06-30")
    Credits::TopUp.call(lesson)
    payment = taken(of: lesson.reload)
    @bank.captured << [ payment.intent_id, 1000 ]
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "RFI", status: "ACCEPTED", amount_cents: 500)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    cancel(at: lesson.starts_at - 2.hours)
    jobs
    assert_left_over 1000, LeftOverPayment::DISTANCE
    refund = @bank.refund_in_web_app(payment.intent_id, 500)
    before = earnings
    staff = User.create!(name: "Staff", email: "payouts@hicoach.app")
    StaffMember.create!(email: staff.email, user: staff, approves_payouts: true)
    Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ refund ], by: staff)
    assert_equal [ 500, 500, before ], [ CardDispute.sole.refunded_cents, LeftOverPayment.sole.enquiry_took_cents, earnings ]
  end

  test "the coach's holiday gives the credit too, and its one notice says so in place of nothing charged" do
    taken
    other = create_confirmed(learner: :sarah_koh, starts_at: lesson.starts_at + 1.day, ends_at: lesson.ends_at + 1.day)
    Holidays::Set.new(daniel, starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 18), now: Time.current).call
    assert_equal %w[cancelled cancelled], [ lesson, other ].map { _1.reload.status }
    assert_equal [ 60 ], batches.map(&:second)
    body = Notification.find_by!(user: sarah, kind: "coach_holiday").body
    assert_includes body, "The S$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel."
    assert_not_includes body, "Nothing is charged"
  end

  test "and so does the notice of a holiday the coach sets for her" do
    taken
    StudentHolidays::Set.new(daniel.user, learners: [ lesson.learner ], coach: daniel, now: Time.current,
                                          starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 17)).call
    assert_equal [ 60 ], batches.map(&:second)
    assert_match(/Cancelled Thu 17 Dec\. The S\$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel\.\z/,
                 Notification.find_by!(user: sarah, kind: "student_holiday_set").body)
  end

  test "a holiday changed to cover the lesson says what became of its money, once" do
    taken
    first = Date.new(2026, 12, 16)
    Holidays::Set.new(daniel, starts_on: first, ends_on: first, now: Time.current).call
    holiday = CoachHoliday.find_by!(coach_profile: daniel, starts_on: first)
    change = lambda do |last|
      Holidays::Change.new(holiday.reload, starts_on: first, ends_on: last, now: Time.current).call
      Notification.where(user: sarah, kind: "coach_holiday_changed").order(:created_at).last.body
    end
    assert_equal "Daniel is now away Wed 16 – Thu 17 Dec. Cancelled Thu 17 Dec. The S$80 already taken from your card came back as " \
                 "1 h of credit for booked or new lessons with Daniel.", change.(Date.new(2026, 12, 17))
    assert_equal "cancelled", lesson.reload.status

    # Another lesson, on a day added later: the notice is about that one.
    create_confirmed(learner: :sarah_koh, starts_at: lesson.starts_at + 1.day, ends_at: lesson.ends_at + 1.day)
    travel 1.minute
    assert_equal "Daniel is now away Wed 16 – Fri 18 Dec. Cancelled Fri 18 Dec.", change.(Date.new(2026, 12, 18))
  end

  test "the coach cancelling gives the credit too, and both read the truth" do
    taken
    Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: "this_lesson", now: Time.current, note: "Court closed").call
    assert_equal [ 60 ], batches.map(&:second)
    told = Notification.find_by!(user: sarah, kind: "lesson_cancelled_by_coach")
    assert_includes Push::Words.for(told).body, "The S$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel."
    assert_not_includes Push::Words.for(told).body, "Nothing is charged"

    # The coach's own page of it, and staff's.
    details = Coach::LessonDetails.new(daniel, Lesson.find(lesson.id), now: Time.current).call
    assert_equal "Your reason: Court closed.", details.dig(:cancellation, :reason_line)
    sees = details[:payment].to_s
    assert_includes sees, "S$80 charged to Sarah's card, 1 credit refunded, 1 left"
    assert_includes sees, "It was taken before the lesson, so it came back to Sarah as credit with you."
    lines = Admin::LessonMoney.new(Lesson.find(lesson.id)).lines.map { [ _1.label, _1.value ] }
    assert_equal [ [ "Taken from the card before the lesson", "S$80" ], [ "Given back as credit", "1 h" ] ], lines
  end

  test "an account switched off: neither the coach nor staff read that nothing is charged beside the money that was" do
    taken
    travel 1.minute
    sarah.update!(switched_off_at: Time.current)
    SwitchedOff.sweep(now: Time.current)
    assert_equal "account_switched_off", lesson.reload.cancellation.reason
    assert_equal [ 60 ], batches.map(&:second)
    details = Coach::LessonDetails.new(daniel, Lesson.find(lesson.id), now: Time.current).call
    assert_equal "HiCoach cancelled this lesson.", details.dig(:cancellation, :reason_line)
    assert_includes Admin::LessonTimeline.new(Lesson.find(lesson.id)).rows.map(&:what), "Cancelled because the account was switched off."
  end

  test "before the coach cancels, the sheet says what becomes of the money, for this lesson and in a holiday" do
    taken
    payment = Lessons::Payment.new(Lesson.find(lesson.id), now: Time.current)
    decision = Cancellations::Rules.decide(lesson: lesson, kind: "coach_other", now: Time.current)
    line = Cancellations::OutcomeLines.for(lesson: payment.lesson, decision: decision, payment: payment, coach_connected: false,
                                           student_connected: false, google: false).first
    assert_equal "The S$80 already taken from the card comes back as 1 h of credit for Sarah.", line
    assert_equal line, Coach::HolidayLines.money(payment, within_24_hours: false)

    away = StudentHolidays::Plan.new(daniel.user, learners: [ lesson.learner ], coach: daniel, now: Time.current,
                                     starts_on: lesson.starts_at.to_date, ends_on: lesson.starts_at.to_date)
    assert_equal [ "Cancelled. #{line}" ], Coach::StudentHolidayReview.new(away, now: Time.current).lines.map(&:detail)
  end

  test "she reports that the coach didn't come: before and while it waits, she reads that the money comes back as credit" do
    taken
    travel_to lesson.starts_at + 12.minutes
    comes_back = "the lesson is cancelled and the S$80 already taken from the card comes back as 1 h of credit."
    assert_includes Student::NoShowPage.new(Lesson.find(lesson.id), sarah).intro_lines.first, comes_back

    NoShows::Report.new(sarah, Lesson.find(lesson.id), now: Time.current).call
    assert_includes page.no_show_line, "If Daniel doesn't, #{comes_back}"

    NoShows::Answer.new(Lesson.find(lesson.id), agree: true, now: Time.current, by: daniel.user).call
    assert_equal [ 60 ], batches.map(&:second)
  end

  test "money found once the lesson was already cancelled, or declined, becomes credit at once" do
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    cancel
    @bank.intent_becomes(intent, "SUCCEEDED")
    # No message ever comes: the holds check finds it as it lets the payment go.
    CardHoldsJob.perform_now
    assert_equal [ [ "taken_early", 60 ] ], batches.map { _1.first(2) }
    assert_equal "credited", CardPayment.find_by!(intent_id: intent).status
    hear(intent)
    assert_equal 1, batches.size
  end

  test "money found once the lesson was over pays for it" do
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    travel_to lesson.ends_at + 1.minute
    lesson.update!(status: "completed")
    @bank.intent_becomes(intent, "SUCCEEDED")
    hear(intent)
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_equal "charged", CardPayment.find_by!(intent_id: intent).status
  end

  test "credit she gets later is left for other lessons" do
    taken
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: lesson.sport, source: "waiver", minutes: 90, added_at: Time.current,
                        expires_on: Date.new(2027, 6, 1))
    Credits::TopUp.call(lesson)
    assert_equal 0, lesson.reload.reserved_credit_minutes
    finish
    assert_equal 90, CreditBatch.sole.left_minutes
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
  end

  test "credit that covered the lesson while the money was on its way goes back to her" do
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    batch = CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: lesson.sport, source: "waiver", minutes: 60, added_at: Time.current,
                                expires_on: Date.new(2027, 6, 1))
    Credits::TopUp.call(lesson)
    assert_equal 0, batch.reload.left_minutes
    @bank.intent_becomes(intent, "SUCCEEDED")
    CardHoldsJob.perform_now
    assert_equal 60, batch.reload.left_minutes
    assert_equal [ "confirmed", 0 ], [ lesson.reload.status, lesson.reserved_credit_minutes ]
    finish
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
  end

  test "a lesson paid partly with credit gives back both parts, each once" do
    batch = CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: lesson.sport, source: "waiver", minutes: 30, added_at: Time.current,
                                expires_on: Date.new(2027, 6, 1))
    Credits::TopUp.call(lesson)
    assert_equal 4000, taken(of: lesson.reload).charged_cents
    cancel
    jobs
    assert_equal [ [ "taken_early", 30 ], [ "waiver", 30 ] ], batches.map { _1.first(2) }.sort
    assert_equal 30, batch.reload.left_minutes
    # The coach and the student read the same: none of it was used.
    sees = Coach::LessonDetails.new(daniel, Lesson.find(lesson.id), now: Time.current).call[:payment][:line]
    assert_equal "S$40 charged to Sarah's card, 1 credit refunded, 1 left", sees
    assert_includes Student::PaymentLine.new(Lesson.find(lesson.id), sarah).call, "1 credit refunded, 1 left"
  end

  test "the lesson moved to another day keeps its money, however far ahead" do
    taken
    moved = t("2026-12-29 10:00")
    lesson.move_to!(moved, moved + 1.hour)
    travel_to moved - 2.days
    jobs
    assert_equal "confirmed", lesson.reload.status
    finish(at: moved + 65.minutes)
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_nothing_more_asked
  end

  test "staff can't make it longer or shorter: they read what to do, and nothing changes" do
    taken
    error = assert_raises(Admin::Refused) do
      Admin::ChangeLesson.call(lesson, by: users(:lisa), now: Time.current, reason: "Asked for more", minutes: 90)
    end
    assert_equal "S$80 was already taken from the card for the lesson on Thu 17 Dec, 10:00 am, so its length can't change. If the coach or " \
                 "the student cancels it, the money comes back as credit with the coach, and the new length can be booked.", error.message
    assert_equal 60, lesson.reload.duration_minutes
  end

  # The money of a lesson cancelled in time, now credit: one payment pays the coach once, as the credit is used.
  def credited(minutes: 60)
    lesson(minutes: minutes)
    taken
    cancel
    assert_empty earned
    PackagePurchase.sole
  end

  def book(day, minutes: 60, **attributes)
    starts_at = t("#{day} 10:00")
    create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + minutes.minutes, **attributes)
      .tap { Credits::Settle.new(_1, now: Time.current).call }
  end

  def end_of(booked)
    travel_to booked.ends_at + 5.minutes
    jobs
    booked.reload
  end

  def paid(source = "package_credit_used") = earned.where(source: source).order(:earned_at, :created_at).pluck(:amount_cents)

  test "the coach is paid when the credit is used: what the cancelled lesson would have brought, once, and the wallet says for what" do
    purchase = credited
    used = book("2026-12-20")
    assert_equal 60, used.reload.reserved_credit_minutes
    card = Coach::LessonCredit.for([ used ], now: Time.current).fetch(used.id)
    assert_equal [ "Paid with 1 h of credit", expected(8000) ], card.values_at(:line, :wallet_cents)
    assert_nil card[:offer_line]
    assert_equal expected(8000), Coach::ExpectedEarnings.new(daniel, now: Time.current).lessons(used.starts_at.all_day).sum(&:last)

    end_of(used)
    3.times { jobs }
    Packages::Earn.expired(now: t("2028-01-10 09:00"))
    assert_equal [ expected(8000) ], earned.pluck(:amount_cents)
    assert purchase.reload.settled?
    assert_equal "Lesson with Sarah Koh, from credit", Coach::Wallet.new(daniel, now: Time.current).title(earned.sole)
    assert_empty @bank.captured
    # It is nobody's package.
    assert_empty Coach::PackageUse.new(daniel).batches
    assert_equal 8000, Admin::Students::Page.new(sarah, now: Time.current).spent_cents
    assert_empty Student::Home.new(sarah, now: Time.current).send(:still_to_renew)
  end

  test "used in parts, each part pays its share, and together they are the whole to the cent" do
    whole = nil
    credited(minutes: 90).then { whole = _1.coach_cents }
    assert_equal expected(12_000), whole
    first, second, third = [ "2026-12-20", "2026-12-21", "2026-12-22" ].map { book(_1, minutes: 30) }
    [ first, second, third ].each { end_of(_1) }
    assert_equal 3, paid.size
    assert_equal whole, paid.sum
    assert(paid.first(2).all? { _1 <= whole / 3.0 })
  end

  test "the fee is the one the cancelled lesson was booked at" do
    purchase = credited
    assert_equal lesson.fee_id, purchase.fee_id
  end

  test "the credit's lesson is cancelled late: the coach is paid from it" do
    credited
    used = book("2026-12-20")
    cancel(at: used.starts_at - 1.hour, of: used)
    assert_equal [ expected(8000) ], earned.pluck(:amount_cents)
  end

  test "the credit's lesson is cancelled in time: nothing is paid, and the credit is there for the next" do
    credited
    cancel(of: book("2026-12-20"))
    assert_empty earned
    assert_equal 60, CreditBatch.sole.left_minutes
    end_of(book("2026-12-21"))
    assert_equal [ expected(8000) ], paid
  end

  test "the credit's lesson is cancelled for weather: the coach is paid, and the weather credit pays nothing more" do
    credited
    used = book("2026-12-20")
    travel_to used.starts_at - 1.hour
    Lessons::CancelByCoach.new(daniel, used.reload, reason: "weather", scope: "this_lesson", now: Time.current, note: nil).call
    assert_equal [ expected(8000) ], earned.pluck(:amount_cents)
    assert_equal [ [ "taken_early", 0 ], [ "weather", 60 ] ], CreditBatch.where(payer: sarah).map { [ _1.source, _1.left_minutes ] }.sort
    end_of(book("2026-12-22"))
    assert_equal [ expected(8000) ], earned.pluck(:amount_cents)
  end

  test "credit past its last day is the coach's, once" do
    credited
    Packages::Earn.expired(now: t("2027-12-11 09:00"))
    assert_empty earned
    2.times { Packages::Earn.expired(now: t("2027-12-12 09:00")) }
    assert_equal [ expected(8000) ], paid("package_credit_expired")
    assert_equal "Credit that expired unused, Sarah Koh", Coach::Wallet.new(daniel, now: Time.current).title(earned.sole)
  end

  test "the coach is removed: what the unused credit is worth goes back to the card, as for package credit" do
    purchase = credited(minutes: 90)
    end_of(book("2026-12-20", minutes: 30))
    share = paid.sum
    daniel.update!(removed_at: Time.current)
    row = Packages::PayBack.preview(daniel, now: Time.current).sole
    assert_equal [ 60, purchase.coach_cents - share, 0 ], [ row.minutes, row.cents, row.wallet_cents ]
    assert_empty Packages::PayBack.left_out(daniel, now: Time.current)

    2.times { Packages::PayBack.call(daniel, now: Time.current) }
    refund = CardRefund.sole
    assert_equal [ purchase.coach_cents - share, purchase.intent_id ], [ refund.amount_cents, refund.intent_id ]
    assert_equal 0, CreditBatch.sole.left_minutes
    assert_equal share, earned.sum(:amount_cents)
    assert_includes Push::Words.for(Notification.find_by!(user: sarah, kind: "package_paid_back")).body, "1 h of tennis credit with Daniel"

    @bank.refuse_refund = true
    CardRefundsJob.perform_now
    assert_equal "#{Copy.money(refund.amount_cents)} for what wasn't used of your 1 h 30 min of tennis credit with Daniel couldn't be sent back to the card you paid with. HiCoach sorts that out.",
                 Notification.find_by!(user: sarah, kind: "refund_failed").body
  end

  def dispute(purchase, status: "REQUIRES_RESPONSE")
    @bank.dispute_becomes("dst_1", intent_id: purchase.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 8000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
  end

  test "her bank takes the payment back before the credit is used: the credit goes, and comes back if HiCoach wins" do
    purchase = credited
    assert_equal purchase, dispute(purchase).package_purchase
    assert_equal 0, CreditBatch.sole.left_minutes
    assert_empty earned
    assert_equal "Sarah disputed the payment for 1 h of tennis credit and the bank took it back. The 1 h not used can't be booked, " \
                 "and pays you nothing unless the dispute is won.", Push::Words.for(Notification.find_by!(user: daniel.user, kind: "package_charge_disputed")).body
    assert_includes Push::Words.for(Notification.find_by!(user: sarah, kind: "package_payment_taken_back")).body,
                    "Your bank took back the S$80 you paid for 1 h of tennis credit with Daniel."

    dispute(purchase, status: "WON")
    assert_equal 60, CreditBatch.sole.left_minutes
    end_of(book("2026-12-20"))
    assert_equal [ expected(8000) ], paid
  end

  test "her bank takes the payment back, and the lesson its credit was booked for is cancelled: she reads why, and of no package" do
    purchase = credited
    booked = book("2026-12-20")
    dispute(purchase)
    Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: Time.current).call
    assert_match(/Nothing is charged\. Your 1 h of unused credit can't be booked: your bank took back the payment for it\.\z/,
                 Student::LessonPage.new(Lesson.find(booked.id), sarah, now: Time.current).intro)
  end

  test "her bank takes the payment back after the credit is used: the coach keeps their pay, and she owes HiCoach that" do
    purchase = credited
    end_of(book("2026-12-20"))
    dispute(purchase)
    assert_equal [ expected(8000) ], earned.pluck(:amount_cents)
    owed = UnpaidCharge.sole
    assert_equal [ expected(8000), sarah ], [ owed.amount_cents, owed.payer ]
    assert_includes Student::CardPage.new(sarah, now: Time.current).line(owed), "isn't paid: your bank took back the payment for it."
  end

  # A lesson of S$87 an hour with HiCoach's code for S$80 off (docs/decisions-to-check.md, M142): the card pays S$7, and as
  # credit an hour brings the coach S$5.74 from it. HiCoach adds S$77.12, for the S$82.86 the full price brings.
  OF_THE_MONEY = 574
  HICOACHS = 7712
  def credited_with_code(minutes: 60, code: { amount_off_cents: 8000 })
    lesson(minutes: minutes, rate_cents: 8700, promo_code: PromoCode.create!(code: "HI80", **code))
    credited(minutes: minutes)
  end

  def wallet_titles = earned.order(:earned_at, :created_at).map { Coach::Wallet.new(daniel, now: Time.current).title(_1) }

  test "HiCoach's code paid most of it: when the hour is used, HiCoach adds its part, once, and the coach has what the full price brings" do
    credited_with_code
    used = book("2026-12-20")
    assert_equal expected(8700), Coach::LessonCredit.for([ used.reload ], now: Time.current).fetch(used.id)[:wallet_cents]
    assert_equal expected(8700), Coach::LessonWorth.new([ used ]).cents(used)
    year = -> { Coach::IncomeStatement.new(daniel, year: "2026", now: t("2026-12-31 20:00")).then { [ _1.paid, _1.received ] } }
    before = year.call
    end_of(used)
    3.times { jobs }
    assert_equal [ [ OF_THE_MONEY ], [ HICOACHS ], expected(8700) ], [ paid, paid("promo_code"), earned.sum(:amount_cents) ]
    assert_equal [ "Lesson with Sarah Koh, from credit", "HiCoach paid for HI80, Sarah Koh" ], wallet_titles
    assert_equal({ lesson.promo_code_id => HICOACHS }, PromoCodes::HicoachPays.paid_by_code([ lesson.promo_code_id ]))
    assert_equal [ 700 + HICOACHS, expected(8700) ], year.call.zip(before).map { _1 - _2 }, "the income statement"
  end

  test "HiCoach's code, and the hour used in parts: each part brings its share, and all of them the whole to the cent" do
    credited_with_code
    parts = [ "2026-12-20", "2026-12-21", "2026-12-22" ].map { book(_1, minutes: 20) }
    says = parts.map { |part| Coach::LessonCredit.for([ part.reload ], now: Time.current).fetch(part.id)[:wallet_cents] }
    parts.each { end_of(_1) }
    assert_equal [ 2570, 2571, 2571 ], paid("promo_code")
    assert_equal says, paid.zip(paid("promo_code")).map(&:sum)
    assert_equal expected(8700), earned.sum(:amount_cents)
  end

  test "HiCoach's code, and the credit's lesson cancelled late or for weather: HiCoach adds its part, as for a lesson with the code" do
    credited_with_code(minutes: 120, code: { percent_off: 50 })
    late, rained = [ "2026-12-20", "2026-12-21" ].map { book(_1) }
    cancel(at: late.starts_at - 1.hour, of: late)
    late_brought = [ paid, paid("promo_code") ].map(&:sole)
    travel_to rained.starts_at - 1.hour
    Lessons::CancelByCoach.new(daniel, rained.reload, reason: "weather", scope: "this_lesson", now: Time.current, note: nil).call
    # Half of S$174 is S$87, but HiCoach's codes take off S$80 at most: the card paid S$94.
    whole = [ expected(9400), expected(17_400) - expected(9400) ]
    assert_equal whole.map { _1 / 2 }, late_brought
    assert_equal whole, [ paid, paid("promo_code") ].map(&:sum)
  end

  test "HiCoach's code, and the credit's lesson cancelled in time: nothing is paid until another lesson uses it" do
    credited_with_code
    cancel(of: book("2026-12-20"))
    assert_empty earned
    end_of(book("2026-12-21"))
    assert_equal expected(8700), earned.sum(:amount_cents)
  end

  test "HiCoach's code, and credit that runs out: no hour was taught, so HiCoach adds nothing" do
    credited_with_code
    2.times { Packages::Earn.expired(now: t("2027-12-12 09:00")) }
    assert_equal [ [ OF_THE_MONEY ], [] ], [ paid("package_credit_expired"), paid("promo_code") ]
  end

  test "HiCoach's code, and the bank takes the S$7 back: unused, nobody is paid; used, the coach keeps all of it and she owes only what the S$7 brought" do
    purchase = credited_with_code
    dispute(purchase)
    assert_empty earned
    dispute(purchase, status: "WON")
    end_of(book("2026-12-20"))
    dispute(purchase)
    assert_equal expected(8700), earned.sum(:amount_cents)
    assert_equal OF_THE_MONEY, UnpaidCharge.sole.amount_cents
  end

  test "HiCoach's code, and the coach is removed: only what the card paid goes back, and HiCoach adds nothing" do
    credited_with_code
    daniel.update!(removed_at: Time.current)
    Packages::PayBack.call(daniel, now: Time.current)
    assert_equal [ OF_THE_MONEY, 0 ], [ CardRefund.sole.amount_cents, earned.count ]
  end

  test "two of HiCoach's codes: the credit's hour and the hour the card pays each bring HiCoach's part for their own" do
    credited_with_code
    second = PromoCode.create!(code: "HALF50", percent_off: 50)
    used = book("2026-12-20", minutes: 120, rate_cents: 8000, promo_code: second)
    assert_equal expected(8700) + expected(8000), Coach::LessonWorth.new([ used.reload ]).cents(used)
    end_of(used)
    own = expected(8000) - expected(4000)
    assert_equal [ own, HICOACHS ].sort, paid("promo_code").sort
    assert_equal expected(8700) + expected(8000), earned.sum(:amount_cents)
    assert_equal own, PromoCodes::HicoachPays.paid_cents(used)
    assert_equal({ lesson.promo_code_id => HICOACHS, second.id => own }, PromoCodes::HicoachPays.paid_by_code([ lesson.promo_code_id, second.id ]))
  end

  # The same lesson, booked with the code typed by Sarah, and the S$7 taken early (M142, side question).
  def booked_with_code(taken_now: true, code: {}, **attributes)
    code = PromoCode.create!(code: "HI80", amount_off_cents: 8000, **code)
    lesson(rate_cents: 8700, **attributes)
    PromoCodes::Uses.count!(code, payer: sarah, on: lesson)
    taken if taken_now
    code
  end

  def code_used? = PromoCodeUse.find_by!(lesson_id: lesson.id).given_back_at.nil?

  def refused(code) = assert_raises(PromoCodes::Refused) { PromoCodes::Uses.refuse_if_spent!(code, sarah, now: Time.current) }.message

  STAYS_USED = "HI80 paid part of that credit, so it counts as used.".freeze

  { "she cancels in time" => ->(t) { t.cancel },
    "the coach cancels" => ->(t) { Lessons::CancelByCoach.new(t.daniel, t.lesson, reason: "other", scope: "this_lesson", now: Time.current, note: "Court closed").call },
    "the coach's holiday" => ->(t) { Holidays::Set.new(t.daniel, starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 17), now: Time.current).call },
    "her own holiday" => ->(t) { StudentHolidays::Set.new(t.sarah, learners: [ t.lesson.learner ], starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 17), now: Time.current).call },
    "the coach didn't come" => lambda { |t|
      t.travel_to t.lesson.starts_at + 12.minutes
      t.assert_includes Student::NoShowPage.new(Lesson.find(t.lesson.id), t.sarah).intro_lines, "HI80 paid part of that credit, so it still counts as used."
      NoShows::Report.new(t.sarah, Lesson.find(t.lesson.id), now: Time.current).call
      NoShows::Answer.new(Lesson.find(t.lesson.id), agree: true, now: Time.current, by: t.daniel.user).call
    },
    "her account is switched off" => lambda { |t|
      t.travel 1.minute
      t.sarah.update!(switched_off_at: Time.current)
      SwitchedOff.sweep(now: Time.current)
    } }.each do |how, off|
    test "HiCoach's code stays used when its lesson's money comes back as credit: #{how}" do
      code = booked_with_code
      off.call(self)
      assert_equal [ "cancelled", [ 60 ], true ], [ lesson.reload.status, batches.map(&:second), code_used? ]
      assert_equal "You've already used HI80. It paid part of a lesson that came back as credit with Daniel.", refused(code)
      assert_includes page.intro, STAYS_USED
    end
  end

  { "the coach declines" => ->(t) { Requests::DeclineBooking.new(t.daniel, Lesson.find(t.lesson.id), now: Time.current).call },
    "the coach doesn't answer in time" => lambda { |t|
      t.travel_to t.lesson.starts_at
      Requests::Lapse.new(now: Time.current).call
    } }.each do |how, off|
    test "HiCoach's code stays used when a request's money comes back as credit: #{how}" do
      code = booked_with_code(status: "waiting_for_coach")
      off.call(self)
      assert_equal [ [ 60 ], true ], [ batches.map(&:second), code_used? ]
      assert_match(/came back as credit with Daniel\.\z/, refused(code))
      assert_includes page.intro, STAYS_USED
    end
  end

  test "only the parent who pays reads about HiCoach's code before the lesson is cancelled or the coach reported" do
    booked_with_code
    GuardianLink.create!(parent: users(:lisa), learner: lesson.learner)
    read = lambda do |user|
      early = Lesson.find(lesson.id)
      [ Student::CancelPage.new(early, scope: "this_lesson", now: Time.current, user: user), Student::NoShowPage.new(early, user) ].map { _1.intro_lines.join(" ") }
    end
    read.(sarah).each { assert_includes _1, "HI80 paid part of that credit, so it still counts as used." }
    read.(users(:lisa)).each do |words|
      assert_includes words, "comes back as 1 h of credit"
      assert_no_match(/HI80/, words)
    end
  end

  test "HiCoach's code that stays used: HiCoach pays its S$77.12 once, when the hour is used" do
    code = booked_with_code
    assert_includes Student::CancelPage.new(Lesson.find(lesson.id), scope: "this_lesson", now: Time.current).intro_lines.join(" "), "HI80 paid part of that credit, so it still counts as used."
    cancel
    end_of(book("2026-12-20"))
    3.times { jobs }
    assert_equal [ [ OF_THE_MONEY ], [ HICOACHS ] ], [ paid, paid("promo_code") ]
    assert_match(/\AYou've already used HI80\./, refused(code))
  end

  test "HiCoach's code comes back when the coach is removed and none of the credit was used; she reads both" do
    code = booked_with_code
    cancel
    daniel.update!(removed_at: Time.current)
    Packages::PayBack.call(daniel, now: Time.current)
    assert_equal [ [ OF_THE_MONEY ], false ], [ CardRefund.pluck(:amount_cents), code_used? ]
    assert_nil PromoCodes::Uses.refuse_if_spent!(code, sarah, now: Time.current)
    assert_match(/HI80 doesn't count as used any more\.\z/, Notification.find_by!(user: sarah, kind: "package_paid_back").body)
    assert_not_includes page.intro, "HI80"
  end

  test "HiCoach's code stays used when the coach is removed after a part of the credit was used" do
    booked_with_code
    cancel
    end_of(book("2026-12-20", minutes: 30))
    daniel.update!(removed_at: Time.current)
    Packages::PayBack.call(daniel, now: Time.current)
    assert_equal [ 1, true, [ HICOACHS / 2 ] ], [ CardRefund.count, code_used?, paid("promo_code") ]
    assert_not_includes Notification.find_by!(user: sarah, kind: "package_paid_back").body, "HI80"
  end

  test "HiCoach's code comes back while the bank has the money, and counts again once the credit is back" do
    code = booked_with_code
    cancel
    dispute(PackagePurchase.sole)
    assert_not code_used?
    dispute(PackagePurchase.sole, status: "WON")
    assert_equal [ 60, true ], [ CreditBatch.sole.left_minutes, code_used? ]
    # Used on another lesson meanwhile, it stays that one's.
    dispute(PackagePurchase.sole)
    PromoCodes::Uses.count!(code, payer: sarah, on: create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00")))
    dispute(PackagePurchase.sole, status: "WON")
    assert_equal [ 60, false, 1 ], [ CreditBatch.sole.left_minutes, code_used?, code.uses.counted.count ]
    daniel.update!(removed_at: Time.current)
    Packages::PayBack.call(daniel, now: Time.current)
    assert_not_includes Notification.find_by!(user: sarah, kind: "package_paid_back").body, "HI80", "it is used, for the other lesson"
  end

  test "HiCoach's code comes back with a hold that is let go, and counts again when the bank's message says the money was taken" do
    booked_with_code(taken_now: false)
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    cancel
    assert_not code_used?
    @bank.approve(intent, issuer_country: "SG")
    @bank.intent_becomes(intent, "SUCCEEDED")
    hear(intent)
    jobs
    assert_equal [ [ 60 ], true ], [ batches.map(&:second), code_used? ]
    # What the bank's page brings her back to, on hicoach.app and in the app.
    assert_equal "Payment for Thu 17 Dec, 10:00 am approved. S$7 was taken from your card. It is 1 h of credit with Daniel now. #{STAYS_USED}",
                 Payments::Approval.new(lesson, sarah, now: Time.current).approved_line(lesson.card_payments.sole)
  end

  test "HiCoach's code and the lesson booked again: used once all along" do
    booked_with_code
    cancel
    book_again
    assert_equal [ true, "held" ], [ code_used?, lesson.card_payments.sole.status ]
    finish
    assert_equal [ [ HICOACHS ], true ], [ paid("promo_code"), code_used? ]
  end

  test "a code of the coach's own comes back as before: HiCoach pays nothing for it" do
    booked_with_code(code: { coach_profile: daniel })
    cancel
    assert_equal [ [ 60 ], false ], [ batches.map(&:second), code_used? ]
    assert_not_includes page.intro, "HI80"
  end

  test "a code of the coach's own: HiCoach adds nothing" do
    credited_with_code(code: { amount_off_cents: 8000, coach_profile: daniel })
    end_of(book("2026-12-20"))
    assert_equal [ OF_THE_MONEY ], earned.pluck(:amount_cents)
  end

  test "made longer with HiCoach's code, then cancelled in time: each credited hour brings the full price's part once it is used" do
    lesson(promo_code: PromoCode.create!(code: "HALF50", percent_off: 50))
    taken_after(minutes: 120)
    jobs
    cancel
    assert_empty earned
    end_of(book("2026-12-20"))
    assert_equal [ [ expected(4000) ], [ expected(8000) - expected(4000) ] ], [ paid, paid("promo_code") ]
  end

  test "disputed while the lesson was ahead, then cancelled: the dispute is the credit's from there" do
    payment = taken
    dispute(payment)
    cancel
    assert_equal PackagePurchase.sole, CardDispute.sole.package_purchase
    assert_equal 0, CreditBatch.sole.left_minutes
    assert_empty earned
    # Booked again while the bank has the money: the card pays as usual.
    book_again
    assert_equal "credited", payment.reload.status
  end

  test "moved credit still pays nothing: this rule is only for money taken early" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: lesson.sport, source: "moved", minutes: 60, added_at: Time.current,
                        expires_on: Date.new(2027, 6, 1))
    Credits::TopUp.call(lesson)
    finish
    assert_empty earned
  end

  # A holiday removed again puts its lessons back.
  def book_again
    lesson.cancellation.destroy!
    lesson.reload.update!(status: "confirmed")
  end

  test "cancelled and then booked again, the credit is the lesson's money again" do
    payment = taken
    cancel
    book_again
    assert_empty batches
    assert_equal 0, PackagePurchase.count
    assert_equal "held", payment.reload.status
    finish
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_nothing_more_asked
  end

  test "booked again once that credit is used: the credit stays used, and the card pays for the lesson as usual" do
    taken
    other = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-18 10:00"), ends_at: t("2026-12-18 11:00"))
    cancel
    Credits::TopUp.call(lesson)
    assert_equal 60, other.reload.reserved_credit_minutes
    book_again
    finish
    assert_equal [ [ "charged", 8000 ], [ "credited", 8000 ] ], lesson.card_payments.pluck(:status, :charged_cents).sort
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_equal [ 60 ], batches.map(&:second)
  end

  test "a card from abroad: the money is kept for the lesson the same way" do
    assert_equal "held", taken(country: "MY").status
    finish
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
  end

  test "a booking the coach hasn't answered: the money waits with it, pays for it once accepted, and is credit once declined" do
    lesson.update!(status: "waiting_for_coach")
    taken
    assert_match(/S\$80 was already taken from your card\. It pays for this lesson, and nothing more is taken\. If the lesson isn't booked, it comes back as 1 h of credit for booked or new lessons with Daniel\.\z/, page.intro)
    lesson.reload.update!(status: "declined")
    assert_equal [ 60 ], batches.map(&:second)
    assert_equal "Daniel couldn't take this time. The S$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel.", page.intro
  end

  test "a request her credit pays for, with only the distance on the card: the distance goes back to the card, and is no credit" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current, expires_on: "2027-06-30")
    lesson(surcharge_cents: 4000, surcharge_km: 12, status: "waiting_for_coach")
    Credits::Settle.new(lesson, now: Time.current).call
    taken
    assert_includes page.intro, "S$40 was already taken from your card. It pays for this lesson, and nothing more is taken. " \
                                "If the lesson isn't booked, it doesn't come back as credit. The S$40 distance charge in it goes back to the card."
    lesson.reload.update!(status: "declined")
    assert_equal [ 4000 ], CardPayment.sole.card_refunds.pluck(:amount_cents)
  end

  test "a request with the lesson and the distance on the card: she reads of both parts before the coach answers" do
    lesson(surcharge_cents: 1000, surcharge_km: 12, status: "waiting_for_coach")
    taken
    assert_match(/If the lesson isn't booked, it comes back as 1 h of credit for booked or new lessons with Daniel, and the S\$10 distance charge in it goes back to the card\.\z/, page.intro)
  end

  test "taking the request back on a page from before the money was taken does nothing until the page says what becomes of it" do
    lesson.update!(status: "waiting_for_coach")
    press = ->(shown) { Requests::TakeBack.new(sarah, Lesson.find(lesson.id), now: Time.current, shown: shown).call }
    old = Requests::TakeBack.shown(Lesson.find(lesson.id))
    taken

    refused = assert_raises(Requests::Refused) { press.(old) }
    assert_equal "What happens to the money for this lesson has changed, so your request isn't taken back yet. Check it and press again.", refused.message
    assert_equal [ "waiting_for_coach", [] ], [ lesson.reload.status, batches ]

    press.(Requests::TakeBack.shown(Lesson.find(lesson.id)))
    assert_equal [ "cancelled", [ 60 ] ], [ lesson.reload.status, batches.map(&:second) ]
  end

  test "days off that take the request back say what becomes of the money, and a review from before it was taken changes nothing" do
    lesson.update!(status: "waiting_for_coach")
    day = lesson.starts_at.in_time_zone.to_date
    plan = -> { StudentHolidays::Plan.new(User.find(sarah.id), learners: [ learners(:sarah_koh) ], starts_on: day, ends_on: day, now: Time.current) }
    said = -> { Student::HolidayReview.new(plan.call, sarah, now: Time.current).lines.map(&:detail) }
    set = ->(shown) { StudentHolidays::Set.new(sarah, learners: [ learners(:sarah_koh) ], starts_on: day, ends_on: day, now: Time.current, shown: shown).call }
    old = plan.call.shown
    assert_equal [ "The request is taken back. Nothing is charged." ], said.call
    taken

    assert_equal "shown_changed", assert_raises(Requests::Refused) { set.(old) }.code
    assert_equal [ "waiting_for_coach", [] ], [ lesson.reload.status, batches ]
    assert_equal [ "The request is taken back. The S$80 already taken from the card comes back as 1 h of credit." ], said.call

    set.(plan.call.shown)
    assert_equal [ "cancelled", [ 60 ] ], [ lesson.reload.status, batches.map(&:second) ]
  end

  test "credit beside money taken early is reserved, for the coach too, until the lesson is over" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current, expires_on: "2027-06-30")
    lesson(minutes: 120)
    Credits::Settle.new(lesson, now: Time.current).call
    assert_equal 60, lesson.reload.reserved_credit_minutes
    taken
    %w[waiting_for_coach confirmed].each do |status|
      lesson.update_columns(status: status)
      assert_includes coach_reads, "1 h of credit reserved, S$80 charged to Sarah's card"
    end
    finish
    assert_includes coach_reads, "1 credit used, 0 left, S$80 charged to Sarah's card"
  end

  test "credit beside money taken early on the coach's link isn't reserved yet, for the coach, until she accepts" do
    CoachStudent.create!(coach_profile: daniel, learner: learners(:sarah_koh), payer: sarah, joined_on: Date.new(2026, 12, 1))
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current, expires_on: "2027-06-30")
    params = { student: { learner_id: learners(:sarah_koh).id, payer_id: sarah.id }, starts_at: t(START).iso8601, duration_minutes: 120, repeats: false,
               place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student", title: "Serve" }
    made = LessonLinks::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    @lesson = made.lesson
    taken
    assert_equal 0, lesson.reload.reserved_credit_minutes
    assert_includes coach_reads, "1 h of credit once Sarah accepts, S$80 charged to Sarah's card"
    LessonLinks::Confirm.new(made.reload, sarah, now: Time.current).call
    assert_equal 60, lesson.reload.reserved_credit_minutes
    assert_includes coach_reads, "1 h of credit reserved, S$80 charged to Sarah's card"
    finish
    assert_includes coach_reads, "1 credit used, 0 left, S$80 charged to Sarah's card"
  end

  test "her account is switched off with the lesson ahead: the money is her credit, and nothing more is taken" do
    taken
    Admin::AccountSwitches.off(sarah, reason: "Asked to be shut out", by: users(:nina), now: Time.current)
    assert_equal "cancelled", lesson.reload.status
    assert_equal [ 60 ], batches.map(&:second)
    jobs
    assert_nothing_more_asked
  end

  test "her bank disputes it before the lesson: it is listed for staff, nothing comes off the coach's wallet, and the coach earns as usual" do
    payment = taken
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    dispute = Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_equal [ payment, 8000 ], [ dispute.card_payment, dispute.amount_cents ]
    waits = "it was taken before the lesson, which hasn't been charged yet. Nothing is off the coach's wallet yet: " \
            "once the lesson is charged it comes off by itself, so don't settle it by hand"
    assert_equal waits, Payments::Chargeback.note(dispute)
    assert_empty earnings
    finish
    # Airwallex's next message about it finds the coach's pay, and takes the disputed amount as for any lesson.
    Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_equal [ [ "chargeback", -8000 ], [ "lesson_charge", expected(8000) ] ], earnings.sort
  end

  test "her bank rules against HiCoach before the lesson: staff are told not to settle it, and the night after the lesson it comes off the coach once" do
    payment = taken
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 8000)
    dispute = Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_match(/once the lesson is charged it comes off by itself, so don't settle it by hand\z/, Payments::Chargeback.note(dispute))
    finish
    travel_to lesson.ends_at.tomorrow.change(hour: 4, min: 39)
    2.times { DisputesJob.perform_now }
    assert_equal [ [ "chargeback", -8000 ], [ "lesson_charge", expected(8000) ] ], earnings.sort
    assert_equal "off the coach's wallet", Payments::Chargeback.note(dispute.reload)
  end

  test "her bank rules against HiCoach and the lesson is cancelled: she keeps the bank's money and not the credit, and the coach loses nothing" do
    payment = taken
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 8000)
    dispute = Payments::Chargeback.new("dst_1", now: Time.current).call
    cancel
    travel_to Time.current.tomorrow.change(hour: 4, min: 39)
    DisputesJob.perform_now
    assert_equal 0, CreditBatch.find_by!(payer: sarah, source: "taken_early").left_minutes
    assert_match(/\A1 h of unused credit taken from the student/, Packages::Chargeback.note(CardDispute.find(dispute.id)))
    assert_empty earnings
  end

  test "HiCoach deciding for her once it was taught gives the money back to the card, as for any charge" do
    taken
    finish
    give = Disagreements::GiveBack.new(Lesson.find(lesson.id), now: Time.current)
    assert_nil give.problem
    assert_equal "1 h (all of it): S$80 to Sarah's card", give.choices.first.last
  end

  test "a hold that Airwallex turns out to have taken, asked for with her absent, is kept the same way" do
    lesson
    @bank.stub(:confirm_hold, ->(id, **) { @bank.intent_becomes(id, "SUCCEEDED") && raise(Payments::Unavailable, "left the hold as SUCCEEDED") }) do
      CardHoldsJob.perform_now
    end
    CardHoldsJob.perform_now
    assert_equal [ [ "held", 8000 ] ], lesson.card_payments.pluck(:status, :charged_cents)
    finish
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_nothing_more_asked
  end

  { "she cancels late" => "2026-12-17 08:00", "Daniel cancels for the weather" => nil }.each do |how, late|
    test "only the distance charge was taken, as credit paid for the lesson, and #{how}: the credit pays Daniel, and the charge goes back to the card" do
      CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: lesson(surcharge_cents: 3000, surcharge_km: 12).sport, source: "waiver",
                          minutes: 60, added_at: Time.current, expires_on: Date.new(2027, 12, 1))
      Credits::Settle.new(lesson, now: Time.current).call
      payment = taken
      assert_equal [ 60, 3000 ], [ lesson.reload.reserved_credit_minutes, payment.charged_cents ]
      if late then cancel(at: t(late))
      else
        travel_to t("2026-12-17 08:00")
        Lessons::CancelByCoach.new(daniel, lesson, reason: "weather", scope: "this_lesson", now: Time.current).call
      end
      3.times { jobs }
      assert_equal [ "charged", 3000 ], payment.reload.values_at(:status, :charged_cents)
      assert_empty earnings
      assert_empty UnpaidCharge.where(lesson: lesson)
      assert_empty @bank.held + @bank.captured
      assert_distance_goes_back(3000)
    end
  end

  test "a new place keeps the distance charge the lesson was paid with" do
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    daniel.update!(trips_start_from: "1 Home Rd", trips_start_place: home)
    lesson(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ])
    taken
    with_places do
      with_trips do
        ticket = Places::Ticket.for(Places.suggest("kallang tennis").first)
        Admin::ChangeLesson.call(lesson, by: users(:nina), now: Time.current, reason: "The court is closed", place_ticket: ticket, place_session: "s")
      end
    end
    assert_equal [ "Kallang Tennis Centre", 0 ], lesson.reload.values_at(:location_name, :surcharge_cents)
    assert_empty Notification.where(kind: "distance_charge_changed")
    finish
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
  end

  # A lesson link anyone can open, for a lesson at S$80 with Daniel.
  def link(starts_at = START)
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { student: { new: true }, starts_at: t(starts_at).iso8601, duration_minutes: 60, repeats: false, place_chosen_by: "coach",
               location_name: "Condo court, East Coast", court_booker: "student", title: "First lesson" }
    LessonLinks::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
  end

  test "a lesson link: the money pays for the lesson once it is confirmed" do
    made = link
    @lesson = made.lesson
    taken
    LessonLinks::Confirm.new(made.reload, sarah, now: Time.current, learner_name: "Sarah Koh").call
    assert_equal [ "confirmed", sarah ], lesson.reload.values_at(:status).push(lesson.payer)
    assert_empty batches
    finish
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_nothing_more_asked
  end

  test "a lesson link nobody confirmed, or someone else did: the money is credit for the one who paid it" do
    made = link
    @lesson = made.lesson
    taken
    travel 1.minute
    give_card(users(:marcus))
    LessonLinks::Confirm.new(made.reload, users(:marcus), now: Time.current, learner_name: "Marcus Tan").call
    assert_equal users(:marcus), lesson.reload.payer
    assert_equal [ [ "taken_early", 60 ] ], batches.map { _1.first(2) }
    assert_equal [ [ "credited", 8000, sarah.id ], [ "held", nil, users(:marcus).id ] ],
                 lesson.card_payments.order(:status).pluck(:status, :charged_cents, :payer_id)

    CreditBatch.delete_all
    @lesson = link("2026-12-17 15:00").lesson
    payment = taken
    LessonLinks::Close.call(lesson.reload, kind: "no_answer_from_student", now: Time.current)
    assert_equal [ "credited", [ [ "taken_early", 60 ] ] ], [ payment.reload.status, batches.map { _1.first(2) } ]
  end

  test "a lesson link that someone else confirms with credit of their own: the money stays the credit of the one who paid it" do
    made = link
    @lesson = made.lesson
    taken
    marcus = users(:marcus)
    CreditBatch.create!(payer: marcus, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current, expires_on: "2027-06-30")
    LessonLinks::Confirm.new(made.reload, marcus, now: Time.current, learner_name: "Marcus Tan").call
    assert_equal [ marcus, 60 ], [ lesson.reload.payer, lesson.reserved_credit_minutes ]
    assert_equal [ [ "taken_early", 60 ] ], batches.map { _1.first(2) }
    2.times { jobs }
    # Neither Marcus nor the coach reads of Sarah's money, before the lesson or once it is called off.
    assert_no_match(/80/, [ Payments::TakenEarly.paid_line(lesson), Payments::TakenEarly.back_clause(lesson, now: Time.current) ].join)
    assert_nil CardPayment.taken(lesson)
    finish
    assert_equal [ [ "taken_early", 60 ] ], batches.map { _1.first(2) }
    assert_equal [ "credited" ], lesson.card_payments.pluck(:status)
    assert_empty earnings.select { _1.first == "lesson_charge" }
  end

  test "money that comes in once someone else has confirmed the link is the credit of the one who paid it, whichever job finds it" do
    [ -> { hear(it) }, ->(_) { CardHoldsJob.perform_now }, ->(_) { finish } ].each_with_index do |finds, i|
      travel_to t("2026-12-12 08:45") + i.hours
      CreditBatch.where(payer: sarah).delete_all
      made = link("2026-12-17 #{10 + i}:00")
      @lesson = made.lesson
      intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
      # Marcus's confirmation got past her payment a moment before it opened.
      lesson.update!(status: "confirmed", payer: users(:marcus), learner: learners(:marcus))
      CreditBatch.create!(payer: users(:marcus), coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current,
                          expires_on: "2027-06-30").credit_uses.create!(lesson: lesson, minutes: 60, status: "reserved")
      lesson.update!(reserved_credit_minutes: 60)
      @bank.intent_becomes(intent, "SUCCEEDED")
      payment = CardPayment.find_by!(intent_id: intent)
      Payments::TakenEarly.record(payment, 8000, now: Time.current) unless i.zero?
      finds.call(intent)
      assert_equal [ "credited", [ [ "taken_early", 60 ] ] ], [ payment.reload.status, batches.map { _1.first(2) } ], "way #{i}"
      assert_empty earnings.select { _1.first == "lesson_charge" }
    end
  end

  # The lesson is changed after she opened her bank's screen and before Airwallex's message.
  def taken_after(minutes: nil, surcharge: nil)
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    Admin::ChangeLesson.call(lesson, by: users(:nina), now: Time.current, reason: "She asked", minutes: minutes) if minutes
    lesson.reload.update!(surcharge_cents: surcharge) if surcharge
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    payment = Payments::Approval.new(lesson.reload, sarah, now: Time.current).finish(intent)
    lesson.reload
    payment
  end

  test "made shorter while her bank's screen was open: the coach earns the lesson, and a dispute takes no more than that from them" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    assert_equal 16_000, payment.charged_cents
    finish
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_left_over 8000, LeftOverPayment::CHANGED
    # Who paid and the coach read what is over until staff settle it. Another parent doesn't.
    line = ->(user) { Student::PaymentLine.new(Lesson.find(lesson.id), user).call }
    assert_equal "S$160 charged to your card, HiCoach is asked to settle the other S$80", line.(sarah)
    assert_equal "S$160 charged to Sarah's card", line.(users(:priya))
    assert_includes coach_reads, "It was taken before the lesson, and pays for it. HiCoach settles the S$80 with Sarah."
    LeftOverPayment.sole.tap do |over|
      over.update!(settled_at: Time.current)
      assert_equal "S$160 charged to your card", line.(sarah)
      assert_no_match(/settle/, coach_reads)
      over.update!(settled_at: nil)
    end
    assert_equal "1 h (all of it): S$80 to Sarah's card", Disagreements::GiveBack.new(Lesson.find(lesson.id), now: Time.current).choices.first.last

    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 16_000)
    dispute = Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_equal [ [ "chargeback", -8000 ] ], earnings - [ [ "lesson_charge", expected(8000) ] ]
    assert_match "S$80 of it off the coach's wallet", Payments::Chargeback.note(dispute.reload)
    assert_equal 8000, Coach::IncomeStatement.new(daniel).send(:paid_for, daniel.coach_earnings.find_by(lesson: lesson, source: "lesson_charge"))
  end

  test "S$80 of the S$160 is HiCoach's to settle: who paid reads only what of it their bank hasn't taken back" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    finish
    line = ->(user = sarah) { Student::PaymentLine.new(Lesson.find(lesson.id), user).call }
    bank = ->(id, stage, status, cents) do
      @bank.dispute_becomes(id, intent_id: payment.intent_id, stage: stage, status: status, amount_cents: cents)
      Payments::Chargeback.new(id, now: Time.current).call
    end
    settles = "HiCoach is asked to settle the other S$80"

    bank.("dst_1", "RFI", "REQUIRES_RESPONSE", 16_000)
    assert_equal "S$160 charged to your card, #{settles}", line.call
    bank.("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE", 16_000)
    assert_equal "S$160 charged to your card, S$160 taken back by the bank", line.call
    # Another parent reads nothing of what their bank does (P57).
    other = -> { Student::PaymentLine.new(Lesson.find(lesson.id), users(:priya)).then { [ _1.call, _1.short, _1.other_payer ] } }
    charged_only = [ "S$160 charged to Sarah's card", "S$160", "Paid by Sarah" ]
    assert_equal charged_only, other.call
    assert_equal "S$160, S$160 back", Student::PaymentLine.new(Lesson.find(lesson.id), sarah).short
    bank.("dst_1", "CHARGEBACK", "WON", 16_000)
    assert_equal "S$160 charged to your card, #{settles}", line.call
    bank.("dst_2", "CHARGEBACK", "LOST", 4000)
    assert_equal "S$160 charged to your card, S$40 taken back by the bank, HiCoach is asked to settle the other S$40", line.call
    assert_equal charged_only, other.call
  end

  test "S$80 of the S$160 is HiCoach's to settle, before the lesson and once it is cancelled: only who paid reads so" do
    lesson(minutes: 120)
    taken_after(minutes: 60)
    reads = ->(user) { Student::LessonPage.new(Lesson.find(lesson.id), user, now: Time.current).intro }
    settles = "HiCoach is asked to settle the other S$80."
    assert reads.(sarah).end_with?("S$160 was already taken from your card. It pays for this lesson, and nothing more is taken. #{settles}")
    assert reads.(users(:priya)).end_with?("S$160 was already taken from Sarah's card. It pays for this lesson, and nothing more is taken.")

    early = Lesson.find(lesson.id)
    assert_includes Payments::TakenEarly.back_clause(early, now: Time.current), "HiCoach is asked to settle the other S$80"
    comes_back = "the S$160 already taken from the card comes back as 1 h of credit"
    assert_equal comes_back, Payments::TakenEarly.back_clause(early, now: Time.current, for_payer: false)
    assert_equal comes_back, Student::NoShowPage.money(early, users(:priya))
    assert_includes Student::NoShowPage.money(early, sarah), "HiCoach is asked to settle the other S$80"

    cancel
    assert reads.(sarah).end_with?("came back as 1 h of credit for booked or new lessons with Daniel, and #{settles}")
    assert reads.(users(:priya)).end_with?("The S$160 already taken from Sarah's card came back as 1 h of credit for booked or new lessons with Daniel.")
  end

  test "S$80 of the S$160 is HiCoach's to settle: the coach still reads so beside a refund or the bank's question, and not once the bank has some of it" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    finish
    settles = "HiCoach settles the other S$80 with Sarah."
    note = -> { Coach::LessonDetails.new(daniel, Lesson.find(lesson.id), now: Time.current).call[:payment][:note] }
    bank = ->(stage, status, cents) do
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: cents)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end

    bank.("RFI", "REQUIRES_RESPONSE", 16_000)
    assert_equal "Sarah's bank is asking about this payment. HiCoach is answering, and nothing has come off your wallet for it. #{settles}", note.call
    bank.("CHARGEBACK", "REQUIRES_RESPONSE", 16_000)
    assert_equal "Sarah disputed this payment and the bank took it back. S$80 is off your wallet, and goes back if the dispute is won.", note.call
    bank.("CHARGEBACK", "WON", 16_000)
    assert_equal "Sarah disputed this payment and the bank gave it back. S$80 is back in your wallet. #{settles}", note.call

    travel 1.hour
    StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
    disagreement = Disagreements::Write.new(Lesson.find(lesson.id), user: sarah, side: "student", text: "It rained.", now: Time.current).call
    Disagreements::Decide.new(disagreement, choice: "refunded-30", decision: "It did.", by: users(:nina), now: Time.current).call
    assert_equal "S$40 is going back to Sarah's card. #{settles}", note.call
    LeftOverPayment.sole.update!(settled_at: Time.current)
    assert_equal "S$40 is going back to Sarah's card.", note.call
  end

  test "made shorter, so S$80 of the S$160 is still with HiCoach: that pays the bank first, for two disputes together, and not once staff had settled it" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    finish
    left_over = payment.reload.left_over_payment
    bank = ->(id, cents, status = "REQUIRES_RESPONSE") do
      @bank.dispute_becomes(id, intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
      Payments::Chargeback.new(id, now: Time.current).call
    end
    off = -> { earnings.sum(&:last) - expected(8000) }

    bank.("dst_1", 5000)
    assert_equal [ 0, 5000 ], [ off.call, LeftOverPayment.find(left_over.id).bank_took_cents ]
    bank.("dst_2", 5000)
    assert_equal [ -2000, 8000 ], [ off.call, LeftOverPayment.find(left_over.id).bank_took_cents ]
    # Staff mark it as settled now that the bank has it. Later messages change nothing.
    travel 1.hour
    left_over.update!(settled_at: Time.current, settled_by: users(:nina))
    bank.("dst_2", 5000, "LOST")
    assert_equal(-2000, off.call)
    # Won after all: S$30 of the S$80 is hers again, so it is on staff's list, until they have given it to her.
    bank.("dst_1", 5000, "WON")
    assert_equal [ 0, 5000, false ], [ off.call, *LeftOverPayment.find(left_over.id).then { [ _1.bank_took_cents, _1.settled? ] } ]
    left_over.reload.update!(settled_at: Time.current, settled_by: users(:nina))

    travel 1.hour
    bank.("dst_3", 5000)
    assert_equal(-5000, off.call)
  end

  # S$160 taken, the lesson costs S$80, and HiCoach decided that S$40 of that goes back, which failed: she is due S$120.
  # Only what the bank took beyond the S$80 HiCoach held and what came off the coach stands in for the S$40.
  { [ 4000 ] => nil, [ 5000 ] => nil, [ 8000 ] => nil, [ 12_000 ] => nil, [ 16_000 ] => 16_000, [ 12_000, 4000 ] => 16_000 }.each do |takes, all|
    test "S$40 that failed to go back is still hers when the bank takes #{takes.join(' and ')} cents, unless that is all of it" do
      lesson(minutes: 120)
      payment = taken_after(minutes: 60)
      finish
      refund = payment.card_refunds.create!(amount_cents: 4000, status: "failed", failure_reason: "no")
      CoachEarning.create!(coach_profile: daniel, lesson: lesson, source: "refund", amount_cents: -4000, earned_at: Time.current)
      takes.each_with_index do |cents, i|
        travel 1.minute
        @bank.dispute_becomes("dst_#{i}", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: cents)
        Payments::Chargeback.new("dst_#{i}", now: Time.current).call
      end
      why = Payments::Chargeback.why_no_refund(CardRefund.find(refund.id))
      all ? assert_equal("The bank gave Sarah S$160 of this payment back, so the S$40 isn't sent any more.", why) : assert_nil(why)
      assert_equal expected(8000) - 4000 - [ takes.sum - 8000, 0 ].max.clamp(0, 4000), earnings.sum(&:last)
    end
  end

  # The same when HiCoach pays the S$40 itself (Disagreements::LateGiveBack). The S$80 HiCoach held was hers already, so only
  # what the bank took beyond it stands in for the S$40.
  { 4000 => nil, 8000 => nil, 10_000 => 2000, 12_000 => 0, 16_000 => 0 }.each do |takes, left|
    test "S$40 that HiCoach gives back itself and that failed to go: the bank takes #{takes} cents" do
      lesson(minutes: 120)
      payment = taken_after(minutes: 60)
      finish
      @bank.refuse_refund = true
      travel_to lesson.reload.ends_at + 3.days
      Disagreements::LateGiveBack.new(Lesson.find(lesson.id), minutes: 30, words: "Daniel left early.", by: approver, now: Time.current).call
      CardRefundsJob.perform_now
      refund = CardRefund.sole
      assert_equal [ 4000, "failed" ], [ refund.amount_cents, refund.status ]
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: takes)
      dispute = Payments::Chargeback.new("dst_1", now: Time.current).call

      why, note = Payments::Chargeback.why_no_refund(CardRefund.find(refund.id)), Payments::Chargeback.note(CardDispute.find(dispute.id))
      if left.nil?
        assert_nil why
        assert_no_match(/own refund/, note)
      elsif left.positive?
        assert_equal "The bank gave Sarah S$100 of this payment back. S$20 of the S$40 is still Sarah's, so settle that by hand.", why
        assert_match(/HiCoach's own refund of S\$40 didn't go through: don't send it again, and give the student the other S\$20 by hand/, note)
      else
        assert_match(/so the S\$40 isn't sent any more\.\z/, why)
        assert_match(/HiCoach's own refund of S\$40 didn't go through: don't send it again(;|\z)/, note)
      end
      assert_equal expected(8000) - [ takes - 8000, 0 ].max, earnings.sum(&:last)
    end
  end

  test "the bank only asked, staff gave the S$80 back by hand, and then the bank took S$80: HiCoach holds nothing, so the coach pays" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    finish
    left_over = payment.reload.left_over_payment
    bank = ->(stage, status) do
      travel 1.day
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
    bank.("RFI", "CHALLENGED")
    left_over.update!(settled_at: Time.current, settled_by: users(:nina))
    bank.("CHARGEBACK", "REQUIRES_RESPONSE")
    assert_equal [ expected(8000) - 8000, 0 ], [ earnings.sum(&:last), LeftOverPayment.find(left_over.id).bank_took_cents ]
  end

  test "lost, marked as settled, and won after all: the S$80 is on staff's list again, once, and what they settle then stays settled" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    finish
    left = -> { LeftOverPayment.find_by!(card_payment: payment) }
    bank = ->(stage, status, cents = 16_000) do
      travel 1.day
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: cents)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
    bank.("CHARGEBACK", "LOST")
    left.call.update!(settled_at: Time.current, settled_by: users(:nina))
    bank.("CHARGEBACK", "LOST")
    assert left.call.settled?
    bank.("PRE_ARBITRATION", "WON")
    assert_equal [ nil, nil, 0, expected(8000) ], [ left.call.settled_at, left.call.settled_by, left.call.bank_took_cents, earnings.sum(&:last) ]

    # They give it to her and mark it.
    left.call.update!(settled_at: Time.current, settled_by: users(:nina))
    bank.("PRE_ARBITRATION", "WON")
    assert left.call.settled?
  end

  # S$160 taken for a lesson of S$80: the bank takes S$30, staff give her the other S$50 and mark it.
  test "lost for S$30, the other S$50 given to her, and won after all: the S$30 is on staff's list, once, and they are told" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    finish
    left = -> { LeftOverPayment.find_by!(card_payment: payment) }
    bank = ->(status, cents = 3000) do
      travel 1.day
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
      capture_error_reports(Payments::Chargeback::CameBack) { Payments::Chargeback.new("dst_1", now: Time.current).call }.map { _1.error.message }
    end
    settle = -> { left.call.update!(settled_at: Time.current, settled_by: users(:nina)) }
    assert_empty bank.("LOST")
    settle.call
    assert_empty bank.("LOST")
    assert_match(/\AS\$30 came back from the bank after staff had settled it by hand: it is the student's\./, bank.("WON").sole)
    assert_equal [ 3000, 8000, false, 0 ], left.call.then { [ _1.still_cents, _1.amount_cents, _1.settled?, _1.bank_took_cents ] }
    assert_empty bank.("WON")
    assert_equal expected(8000), earnings.sum(&:last)

    # They give it to her and mark it. HiCoach then holds nothing more of it.
    settle.call
    assert_empty bank.("WON")
    assert left.call.settled?
    bank.("LOST")
    assert_equal [ expected(8000) - 3000, 0 ], [ earnings.sum(&:last), left.call.bank_took_cents ]
  end

  test "S$30 is on staff's list again, and the bank takes S$80 of the payment before they give it to her: S$30 of that is HiCoach's, S$50 the coach's" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    finish
    [ [ "LOST", 3000 ], [ "WON", 3000 ], [ "LOST", 8000 ] ].each do |status, cents|
      travel 1.day
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      travel 1.hour
      payment.reload.left_over_payment.update!(settled_at: Time.current, settled_by: users(:nina)) if cents == 3000 && status == "LOST"
    end
    assert_equal [ expected(8000) - 5000, 3000 ], [ earnings.sum(&:last), LeftOverPayment.sole.bank_took_cents ]
  end

  test "two disputes take S$30 and S$50 of it, staff mark it, and they are won one after the other: all S$80 is hers, told in two parts" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    finish
    bank = ->(id, status, cents) do
      travel 1.day
      @bank.dispute_becomes(id, intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
      capture_error_reports(Payments::Chargeback::CameBack) { Payments::Chargeback.new(id, now: Time.current).call }.size
    end
    bank.("dst_1", "LOST", 3000)
    bank.("dst_2", "LOST", 5000)
    LeftOverPayment.sole.update!(settled_at: Time.current, settled_by: users(:nina))
    left = -> { LeftOverPayment.sole.then { [ _1.still_cents, _1.bank_took_cents, _1.settled? ] } }
    assert_equal 1, bank.("dst_1", "WON", 3000)
    assert_equal [ 8000, 5000, false ], left.call
    # They give her the S$30, and the other comes back too.
    LeftOverPayment.sole.update!(settled_at: Time.current, settled_by: users(:nina))
    assert_equal 1, bank.("dst_2", "WON", 5000)
    assert_equal [ 5000, 0, false ], left.call
    assert_equal expected(8000), earnings.sum(&:last)
  end

  test "the bank gave the S$80 back, staff gave it to her, and the bank takes it again: the coach pays" do
    lesson(minutes: 120)
    payment = taken_after(minutes: 60)
    finish
    bank = ->(stage, status) do
      travel 1.day
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
    bank.("CHARGEBACK", "REQUIRES_RESPONSE")
    assert_equal expected(8000), earnings.sum(&:last)
    bank.("CHARGEBACK", "WON")
    payment.reload.left_over_payment.update!(settled_at: Time.current, settled_by: users(:nina))
    bank.("PRE_ARBITRATION", "REQUIRES_RESPONSE")
    assert_equal expected(8000) - 8000, earnings.sum(&:last)
  end

  test "made shorter and then cancelled: credit for the lesson, and staff are asked to settle the other part" do
    lesson(minutes: 120)
    taken_after(minutes: 60)
    cancel
    assert_equal [ [ "taken_early", 60 ] ], batches.map { _1.first(2) }
    assert_left_over 8000, LeftOverPayment::CHANGED
    assert_equal 8000, PackagePurchase.sole.charged_cents
    assert_includes page.intro, "The S$160 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel, and HiCoach is asked to settle the other S$80."
  end

  test "made shorter, cancelled and booked again: the lesson has its money back, and staff have nothing left to settle until it is over" do
    lesson(minutes: 120)
    taken_after(minutes: 60)
    cancel
    assert_left_over 8000, LeftOverPayment::CHANGED
    book_again
    assert_equal 0, LeftOverPayment.count
    finish
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_left_over 8000, LeftOverPayment::CHANGED
  end

  test "charged from two places at once, the money taken early pays the coach once" do
    payment = taken
    travel_to lesson.ends_at + 5.minutes
    other = Lesson.find(lesson.id)
    charge = Payments::Charge.new(lesson, now: Time.current)
    first = true
    charge.define_singleton_method(:keep) do |early|
      Payments::Charge.new(other, now: Time.current).call if first
      first = false
      super(early)
    end
    charge.call
    assert_equal "charged", payment.reload.status
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
  end

  test "made longer while her bank's screen was open: as a hold that no longer covers it, the money is let go, pays its part as credit, and the card is held for the rest" do
    payment = taken_after(minutes: 120)
    assert_equal [ "credited", 60 ], [ payment.reload.status, lesson.reserved_credit_minutes ]
    assert_equal "Payment for Thu 17 Dec, 10:00 am approved. S$80 was taken from your card. It is 1 h of credit with Daniel now, and pays for part of this lesson.",
                 Payments::Approval.new(lesson, sarah, now: Time.current).approved_line(payment)
    # Staff read the same, though the lesson goes ahead.
    assert_equal "Taken before the lesson, and became credit", Admin::StudentPayments.new(sarah).rows.find { _1.record == payment }.what
    2.times { jobs }
    assert_equal [ 8000 ], @bank.held.map(&:last)
    finish
    assert_equal [ 8000 ], @bank.captured.map(&:last)
    assert_equal [ [ "lesson_charge", expected(8000) ], [ "package_credit_used", expected(8000) ] ], earnings.sort
    assert_equal 0, LeftOverPayment.count
  end

  # M166: agreed at S$160, S$80 taken. The coach is paid for that part, and what wasn't taken is owed.
  def assert_rest_owed(payment, tells: 8000)
    lesson.reload
    owed = lesson.unpaid_charge
    assert_equal [ "credited", 60 ], [ payment.reload.status, lesson.reserved_credit_minutes ]
    assert_equal [ 8000, "made_longer", false ], [ owed.amount_cents, owed.reason, owed.paid? ]
    assert_equal [ [ "package_credit_used", expected(8000) ] ], earnings
    assert_equal [ tells ], Notification.where(user: sarah, kind: "lesson_unpaid").map { _1.data["amount_cents"] }
    assert_empty @bank.held + @bank.captured, "the card isn't asked for the rest by itself"

    card = Student::CardPage.new(sarah, now: Time.current)
    assert_equal 8000, card.shown_cents.to_i
    Payments::Unpaid.pay(sarah, now: Time.current, shown_cents: card.shown_cents)
    assert_equal [ 8000 ], @bank.captured.map(&:last)
    assert owed.reload.paid?
    assert_equal [ [ "lesson_charge", expected(8000) ], [ "package_credit_used", expected(8000) ] ], earnings.sort
    2.times { jobs }
    assert_equal [ 1, 2 ], [ @bank.captured.size, earnings.size ]
    assert_equal 0, LeftOverPayment.count
  end

  # Her bank's screen is open for S$80 while staff make the lesson 2 hours. Airwallex's message waits for the caller.
  def approved_late
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    Admin::ChangeLesson.call(lesson, by: users(:nina), now: Time.current, reason: "She asked", minutes: 120)
    @bank.approve(intent)
    intent
  end

  test "made longer, and the money comes in once it was taught, before it is charged: it pays its part, and the rest is owed" do
    intent = approved_late
    travel_to lesson.reload.ends_at + 1.minute
    @bank.intent_becomes(intent, "SUCCEEDED")
    payment = hear(intent)
    jobs
    coach = Coach::LessonDetails.new(daniel, lesson.reload, now: Time.current).call.fetch(:payment)
    assert_equal [ "1 credit used, 0 left, S$80 not paid yet",
                   "Sarah paid for part of the lesson before it was made longer. Sarah can't book again until the rest is paid, and you're paid for it once the money arrives." ],
                 coach.values_at(:line, :note)
    assert_equal "Payment for Thu 17 Dec, 10:00 am approved. S$80 was taken from your card. It is 1 h of credit with Daniel now, and pays for part of this lesson.",
                 Payments::Approval.new(lesson, sarah, now: Time.current).approved_line(payment)
    assert_rest_owed(payment)
  end

  test "made longer, and the money comes in once all of it was owed: what is owed comes down to the rest" do
    intent = approved_late
    travel_to lesson.reload.ends_at + 1.minute
    lesson.update!(status: "completed")
    Payments::Unpaid.record(lesson, CardPayment.find_by!(intent_id: intent), now: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    assert_rest_owed(hear(intent), tells: 16_000)
  end

  test "made longer and cancelled late, with the money coming in after: the cancellation is paid in part, and the rest is owed" do
    intent = approved_late
    cancel(at: lesson.reload.starts_at - 2.hours)
    @bank.intent_becomes(intent, "SUCCEEDED")
    payment = hear(intent)
    jobs
    assert_equal [ "credited", 8000 ], [ payment.reload.status, lesson.reload.unpaid_charge.amount_cents ]
    assert_equal [ [ "package_credit_used", expected(8000) ] ], earnings
  end

  test "made longer, all of it owed, and HiCoach has paid the coach: the money is HiCoach's, and the coach isn't paid again" do
    intent = approved_late
    travel_to lesson.reload.ends_at + 1.minute
    lesson.update!(status: "completed")
    charge = Payments::Unpaid.record(lesson, CardPayment.find_by!(intent_id: intent), now: Time.current)
    StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true) unless StaffMember.approves_payouts?(users(:lisa))
    Payments::Unpaid.cover(charge, by: users(:lisa), now: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    told = capture_error_reports(Payments::Charge::LessTaken) { hear(intent) }
    assert_equal [ "Lesson #{lesson.id}: S$80 was taken and S$160 was to be paid" ], told.map { _1.error.message }
    assert charge.reload.paid?
    assert_equal [ [ "lesson_charge", expected(16_000) ] ], earnings
  end

  # Agreed at S$160, all of it owed, and HiCoach has paid the coach S$153.24. Yields, then the S$80 her bank's screen asked for comes in.
  def covered_then_part_paid(starts: START, cancelled: false)
    travel_to t(starts) - 5.days
    daniel.coach_earnings.delete_all
    lesson(starts_at: t(starts))
    intent = approved_late
    cancelled ? cancel(at: lesson.reload.starts_at - 2.hours) : travel_to(lesson.reload.ends_at + 1.minute)
    lesson.update!(status: "completed") unless cancelled
    charge = Payments::Unpaid.record(lesson, CardPayment.find_by!(intent_id: intent), now: Time.current)
    Payments::Unpaid.cover(charge, by: approver, now: Time.current)
    yield if block_given?
    @bank.intent_becomes(intent, "SUCCEEDED")
    hear(intent)
    2.times { jobs }
    assert_equal [ [ "charged", 8000 ] ], lesson.card_payments.pluck(:status, :charged_cents)
    # The stand-in for Airwallex sends back only what it knows was taken.
    @bank.captured << [ intent, 8000 ]
    charge
  end

  # What students paid, HiCoach's fee and what the coach received.
  def yearly(year = 2026)
    statement = Coach::IncomeStatement.new(CoachProfile.find(daniel.id), year: year)
    assert_equal year, statement.year
    [ statement.paid, statement.fee, statement.received ]
  end

  def give_all_back(minutes: 120, **decided)
    disagreement = Disagreement.create!(lesson: Lesson.find(lesson.id), side: "student", opened_by: sarah, opened_at: Time.current, reason: "It was rained off.")
    Disagreements::Decide.new(disagreement, choice: "refunded-#{minutes}", decision: "It was.", by: approver, now: Time.current, **decided).call
  end

  def cover_note(**how) = Disagreements::GiveBack.new(Lesson.find(lesson.id), now: Time.current, **how).cover_note
  def in_wallet = earnings.sum(&:last)
  def coach_told = Disagreements::Page.new(Lesson.find(lesson.id), side: "coach", viewer: daniel.user, now: Time.current).line

  test "HiCoach has paid the coach for all S$160 and only S$80 comes in: the yearly statement has the S$160 she owed, and no fee below zero" do
    whole = [ 16_000, 676, 15_324 ]
    charge = covered_then_part_paid { assert_equal whole, yearly }
    assert_equal whole, yearly
    assert_raises(Admin::Refused) { Payments::Unpaid.mark_paid(charge.reload, to: "hicoach", by: approver, now: Time.current) }
    assert_equal whole, yearly, "the other S$80, passed on by hand, isn't counted again"
  end

  test "the same for a late cancellation, and what goes back to her card then comes off once" do
    covered_then_part_paid(cancelled: true)
    assert_equal [ 16_000, 676, 15_324 ], yearly
    give_all_back
    # He received nothing. The S$6.76 is HiCoach's fee on what was owed, which the statement leaves where it was counted.
    assert_equal [ 676, 676, 0 ], yearly
  end

  # M255.
  test "the whole lesson goes back: S$80 to her card, and the coach keeps nothing of the S$153.24, as staff read first" do
    covered_then_part_paid
    assert_equal "HiCoach paid Daniel S$153.24 for this lesson while Sarah still owed it, and Sarah's card has paid S$80 since. " \
                 "If all of the lesson goes back, the other S$73.24 comes off Daniel's wallet too.", cover_note
    give_all_back
    2.times { [ CardRefundsJob, CardChargesJob ].each(&:perform_now) }
    assert_equal [ [ "lesson_charge", 15_324 ], [ "refund", -8000 ], [ "refund", -7324 ] ].sort, earnings.sort
    assert_equal [ 0, [ 8000 ] ], [ in_wallet, @bank.refunds_of(lesson.card_payments.sole.intent_id).map { _1.amount_cents } ]
    assert_includes coach_told, "S$80 goes back to Sarah's card and comes off your wallet. The other S$73.24 HiCoach paid you for it comes off your wallet too."
    assert_not_includes Disagreements::Page.new(Lesson.find(lesson.id), side: "student", viewer: sarah, now: Time.current).line, "73.24"
    # Her bank takes the S$80 as well: nothing more is Daniel's to give.
    @bank.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 8000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_equal 0, in_wallet
  end

  # A lesson of 3 hours. An hour of a package pays S$76.37 of it, and HiCoach covers what the card owes, less HiCoach's own code.
  def credit_pays_an_hour(at:, percent_off: nil)
    travel_to t(START) - 5.days
    daniel.coach_earnings.delete_all
    lesson(promo_code: percent_off && PromoCode.create!(code: "HICOACH", percent_off: percent_off))
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.approve(intent)
    lesson.reload.update!(ends_at: lesson.starts_at + 3.hours)
    buy_an_hour if at == :booked
    travel_to lesson.ends_at + 1.minute
    lesson.reload.update!(status: "completed")
    charge = Payments::Unpaid.record(lesson, CardPayment.find_by!(intent_id: intent), now: Time.current)
    buy_an_hour if at == :owed
    Payments::Unpaid.cover(charge.reload, by: approver, now: Time.current)
    buy_an_hour if at == :covered
    @bank.intent_becomes(intent, "SUCCEEDED")
    hear(intent)
    2.times { jobs }
    @bank.captured << [ intent, lesson.card_payments.sole.charged_cents ]
  end

  def buy_an_hour
    package = Package.create!(coach_profile: daniel, sport: lesson.sport, hours: 2, price_cents: 16_000, payout: "per_lesson", expiry_weeks: 12)
    purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: lesson.sport, payer: sarah, fee: lesson.fee, hours: 2, price_cents: 16_000,
                                       charged_cents: 16_000, payout: "per_lesson", expiry_weeks: 12, status: "paid", paid_at: Time.current, intent_id: "int_package")
    batch = purchase.create_credit_batch!(payer: sarah, coach_profile: daniel, sport: lesson.sport, source: "package", minutes: 60,
                                          added_at: Time.current, expires_on: Date.new(2030, 1, 1))
    Credits::TopUp.call(batch)
    Packages::PayOwed.call(purchase, now: Time.current)
  end

  # What the credit paid him stays his, as in any lesson given back, and the hour is Sarah's again. Bought after HiCoach had
  # paid him, credit pays nothing of the lesson. What HiCoach paid for its own code stays his too, as without the cover.
  { "when it was booked" => [ :booked, nil, 7637, 60, 8000 ], "while it was owed" => [ :owed, nil, 7637, 60, 8000 ],
    "only after HiCoach had paid him" => [ :covered, nil, 0, 0, 8000 ],
    "when it was booked, with 20% off by HiCoach's code" => [ :booked, 20, 7637 + 3085, 60, 6400 ],
    "while it was owed, with 20% off by HiCoach's code" => [ :owed, 20, 7637 + 3085, 60, 6400 ] }.each do |bought, (at, percent_off, his, back, card)|
    test "credit bought #{bought}, and the whole lesson goes back: nothing of what HiCoach covered is left" do
      credit_pays_an_hour(at: at, percent_off: percent_off)
      cover = expected(lesson.reload.unpaid_charge.amount_cents)
      assert_equal his + cover, in_wallet
      give_all_back(minutes: 180)
      assert_equal [ his, card ], [ in_wallet, CardRefund.sum(:amount_cents) ]
      assert_equal back, CreditBatch.where(lesson: lesson, source: "decision").sum(:minutes)
      assert_includes coach_told, "The other #{Copy.money(cover - card)} HiCoach paid you for it comes off your wallet too."
    end
  end

  test "only an hour of it goes back: S$80 comes off, and he keeps the S$73.24" do
    covered_then_part_paid
    give_all_back(minutes: 60)
    assert_equal 7324, in_wallet
    assert_not_includes coach_told, "73.24"
  end

  test "her bank is asking about the S$80: all of it is off his wallet once, whatever the bank decides" do
    %w[LOST WON].each do |ends|
      ActiveRecord::Base.transaction do
        @lesson = nil
        covered_then_part_paid
        intent = lesson.card_payments.sole.intent_id
        @bank.dispute_becomes("dst_1", intent_id: intent, stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        give_all_back
        assert_equal 0, in_wallet
        %W[REQUIRES_RESPONSE #{ends}].each do |status|
          @bank.dispute_becomes("dst_1", intent_id: intent, stage: "CHARGEBACK", status: status, amount_cents: 8000)
          Payments::Chargeback.new("dst_1", now: Time.current).call
          assert_equal 0, in_wallet, "#{ends}, #{status}"
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  # Who pays the S$80 that went back at Airwallex is staff's to say. The S$73.24 comes off either way.
  { "coach" => 0, "hicoach" => 8000 }.each do |who, left|
    test "somebody gave the S$80 back at Airwallex already, and staff say that #{who} pays it: S$#{left / 100} is left in his wallet" do
      covered_then_part_paid
      @bank.refund_in_web_app(lesson.card_payments.sole.intent_id, 8000)
      give_all_back(by_hand_cents: 8000, by_hand_paid_by: who)
      assert_equal left, in_wallet
      assert_includes coach_told, "The other S$73.24 HiCoach paid you for it comes off your wallet too."
    end
  end

  test "after the 48 hours HiCoach pays what goes back, so nothing comes off his wallet and staff read nothing of it" do
    covered_then_part_paid
    travel 3.days
    assert_nil cover_note(hicoach_pays: true)
    Disagreements::LateGiveBack.new(Lesson.find(lesson.id), minutes: 120, words: "It was rained off.", by: approver, now: Time.current).call
    assert_equal 15_324, in_wallet
  end

  test "the same with the S$80 in the next year: this year has the S$160, and the next what comes off again" do
    covered_then_part_paid(starts: "2026-12-31 20:00") { travel_to t("2027-01-05 10:00") }
    assert_equal [ [ 16_000, 676, 15_324 ], [ 0, 0, 0 ] ], [ yearly, yearly(2027) ]
    give_all_back
    assert_equal [ [ 16_000, 676, 15_324 ], [ -15_324, 0, -15_324 ] ], [ yearly, yearly(2027) ]
  end

  # All S$160 is owed, and the S$80 is taken. HiCoach has recorded that and gets no further: the server stops there.
  def recorded_and_stopped
    intent = approved_late
    travel_to lesson.reload.ends_at + 1.minute
    lesson.update!(status: "completed")
    charge = Payments::Unpaid.record(lesson, CardPayment.find_by!(intent_id: intent), now: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::TakenEarly.stub(:follow, nil) { hear(intent) }
    [ charge, CardPayment.find_by!(intent_id: intent) ]
  end

  test "HiCoach pays the coach between the S$80 being recorded and put to use: the coach is paid once, and the money is HiCoach's" do
    charge, payment = recorded_and_stopped
    StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true) unless StaffMember.approves_payouts?(users(:lisa))
    Payments::Unpaid.cover(charge, by: users(:lisa), now: Time.current)
    2.times { jobs }
    assert_equal [ [ "lesson_charge", expected(16_000) ] ], earnings
    assert_equal [ "charged", true ], [ payment.reload.status, charge.reload.paid? ]
    assert_empty batches
  end

  test "the S$80 is disputed in that same gap: the coach is paid for the first hour, whoever wins" do
    charge, payment = recorded_and_stopped
    dispute = lambda do |status|
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
    dispute.("REQUIRES_RESPONSE")
    2.times { jobs }
    first_hour = [ [ "package_credit_used", expected(8000) ] ]
    assert_equal first_hour, earnings
    assert_equal 8000, charge.reload.amount_cents
    # The bank has the S$80, so Sarah owes HiCoach what the coach keeps for that hour, as for any used credit.
    assert_equal [ expected(8000) ], UnpaidCharge.owing.where.not(package_purchase_id: nil).pluck(:amount_cents)
    dispute.("WON")
    assert_equal first_hour, earnings
    assert_empty UnpaidCharge.owing.where.not(package_purchase_id: nil)
    assert_equal 8000, charge.reload.amount_cents
  end

  # All S$160 is owed. Sarah's bank asks about the S$80 before HiCoach hears that it was taken. The block is what happens
  # until HiCoach wins. pays: what the coach has then.
  def disputed_unheard_then_won(pays: [ [ "package_credit_used", 7612 ] ])
    intent = approved_late
    travel_to lesson.reload.ends_at + 1.minute
    lesson.update!(status: "completed")
    charge = Payments::Unpaid.record(lesson, CardPayment.find_by!(intent_id: intent), now: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    dispute = lambda do |stage, status|
      @bank.dispute_becomes("dst_1", intent_id: intent, stage: stage, status: status, amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      hear(intent)
      2.times { jobs }
    end
    dispute.("RFI", "CHALLENGED")
    assert_equal [ 16_000, false, [] ], [ charge.reload.amount_cents, charge.paid?, earnings ]
    assert_equal [ 8000 ], LeftOverPayment.open.pluck(:amount_cents)
    yield if block_given?
    dispute.("RFI", "WON")
    assert_equal pays, earnings
    CardPayment.find_by!(intent_id: intent)
  end

  test "the S$80 is disputed before HiCoach hears of it: all S$160 stays owed, and once HiCoach wins it pays its part" do
    assert_rest_owed(disputed_unheard_then_won, tells: 16_000)
  end

  test "the same, and staff had settled the S$80 by hand meanwhile: it pays for nothing, and all S$160 stays owed" do
    payment = disputed_unheard_then_won(pays: []) { LeftOverPayment.sole.update!(settled_at: Time.current, settled_by: users(:nina)) }
    owed = lesson.reload.unpaid_charge
    assert_equal [ "needs_action", 16_000, false ], [ payment.status, owed.amount_cents, owed.paid? ]
    assert_equal [ users(:nina), 8000 ], LeftOverPayment.sole.then { [ _1.settled_by, _1.amount_cents ] }
    assert_empty batches

    Payments::Unpaid.settle(owed, now: Time.current)
    assert_equal [ true, [ 16_000 ], [ [ "lesson_charge", expected(16_000) ] ] ], [ owed.reload.paid?, @bank.captured.map(&:last), earnings ]
  end

  # The answer to the hold for S$80 never came, and Airwallex took the money.
  test "the charge itself finds the S$80 at the end of a lesson that costs S$160 by then: it pays its part, and the rest is owed" do
    held_unheard
    @bank.intent_becomes(lesson.card_payments.sole.intent_id, "SUCCEEDED")
    CardChargesJob.perform_now
    assert_rest_owed(lesson.card_payments.sole)
  end

  { "after the lesson" => "completed", "after a late cancellation" => "cancelled" }.each do |what, status|
    test "all S$160 owed #{what}, and the S$80 was taken unheard: Approve asks for the S$80 that is left" do
      first = approved_late
      if status == "cancelled" then cancel(at: lesson.reload.starts_at - 2.hours)
      else
        travel_to lesson.reload.ends_at + 1.minute
        lesson.update!(status: status)
      end
      charge = Payments::Unpaid.record(lesson, CardPayment.find_by!(intent_id: first), now: Time.current)
      @bank.intent_becomes(first, "SUCCEEDED")
      assert_equal "amount_changed", approve_again(shown: 16_000)
      assert_equal 8000, charge.reload.amount_cents
      second = approve_again(shown: 8000)
      assert_equal [ 8000 ], asked
      @bank.approve(second)
      Payments::Approval.new(Lesson.find(lesson.id), sarah, now: Time.current).finish(second)
      assert charge.reload.paid?
      assert_equal [ 8000 ], @bank.captured.map(&:last)
      assert_equal expected(8000) * 2, earnings.sum(&:last)
    end
  end

  # "Approve" pressed on a page that says shown. Returns the new screen's payment at Airwallex, or why there is none.
  def approve_again(shown: nil)
    Payments::Approval.new(Lesson.find(lesson.id), sarah, now: Time.current).start(shown_cents: shown).fetch(:intent_id)
  rescue Requests::Refused => e
    e.code
  end

  # Her bank took the S$80 of the first screen, and neither the app nor Airwallex's message said so.
  def taken_unheard(intent)
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
  end

  def asked = CardPayment.where(lesson_id: lesson.id, status: "needs_action").pluck(:amount_cents)

  test "made longer after S$80 was taken unheard: Approve asks for the S$80 that is left, on a page that says so, not for S$160" do
    first = approve_again
    Admin::ChangeLesson.call(lesson, by: users(:nina), now: Time.current, reason: "She asked", minutes: 120)
    taken_unheard(first)
    assert_equal "amount_changed", approve_again(shown: 16_000)
    assert_empty asked
    second = approve_again(shown: 8000)
    assert_equal [ 8000 ], asked
    @bank.approve(second)
    hear(second)
    finish
    assert_equal [ [ "lesson_charge", expected(8000) ], [ "package_credit_used", expected(8000) ] ], earnings.sort
    assert_equal [ 8000 ], @bank.captured.map(&:last)
    assert_empty LeftOverPayment.all
  end

  test "an older app that doesn't send what its page said is asked for what is left too" do
    first = approve_again
    Admin::ChangeLesson.call(lesson, by: users(:nina), now: Time.current, reason: "She asked", minutes: 120)
    taken_unheard(first)
    approve_again
    assert_equal [ 8000 ], asked
  end

  # The lesson is over, and S$80 is owed.
  def owed_unheard
    first = approve_again
    travel_to lesson.ends_at + 1.minute
    lesson.update!(status: "completed")
    owed = Payments::Unpaid.record(lesson, CardPayment.find_by!(intent_id: first), now: Time.current)
    [ first, owed ]
  end

  test "owed, and the S$80 was taken unheard: Approve pressed twice opens no second screen, and the lesson is paid once" do
    first, owed = owed_unheard
    taken_unheard(first)
    assert_equal %w[nothing_to_approve nothing_to_approve], [ approve_again(shown: 8000), approve_again(shown: 8000) ]
    assert owed.reload.paid?
    hear(first)
    2.times { jobs }
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_equal [ [ "charged", 8000 ] ], lesson.card_payments.pluck(:status, :charged_cents)
    assert_empty LeftOverPayment.all
  end

  test "owed, with the screen open on two phones: the second lets the first go, and money the second took is found by a third press" do
    first, owed = owed_unheard
    second = approve_again
    assert_equal [ "CANCELLED", [ 8000 ] ], [ @bank.intent(first).status, asked ]
    taken_unheard(second)
    assert_equal "nothing_to_approve", approve_again
    assert owed.reload.paid?
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
  end

  test "owed, and Airwallex's message says the S$80 was taken while the screen is open: the screen's end and another press ask for nothing" do
    first, owed = owed_unheard
    taken_unheard(first)
    hear(first)
    assert_equal "charged", Payments::Approval.new(Lesson.find(lesson.id), sarah, now: Time.current).finish(first).status
    assert_equal "nothing_to_approve", approve_again
    assert owed.reload.paid?
    assert_equal [ [ "lesson_charge", expected(8000) ] ], earnings
    assert_empty @bank.captured
  end

  test "owed, and Airwallex can't be asked about the earlier payment: no screen opens, and the payment stays as it was" do
    first, owed = owed_unheard
    taken_unheard(first)
    @bank.down = true
    assert_raises(Payments::Unavailable) { approve_again }
    @bank.down = false
    assert_equal [ [ first, "needs_action" ] ], lesson.card_payments.pluck(:intent_id, :status)
    assert_not owed.reload.paid?
  end

  # A hold for S$80 was asked for, its answer never came, and the lesson was then made 2 hours. It is over now.
  def held_unheard
    @bank.stub(:confirm_hold, ->(*, **) { raise Payments::OutOfReach, "no answer" }) { lesson && CardHoldsJob.perform_now }
    @bank.approve(lesson.card_payments.sole.intent_id)
    Admin::ChangeLesson.call(lesson, by: users(:nina), now: Time.current, reason: "She asked", minutes: 120)
    travel_to lesson.reload.ends_at + 1.minute
  end

  test "a hold for less than the lesson costs, found only when it ends: it is let go, and the card is asked for all of it" do
    held_unheard
    2.times { CardChargesJob.perform_now }
    assert_equal [ [ "charged", 16_000 ], [ "released", nil ] ], lesson.card_payments.pluck(:status, :charged_cents).sort
    assert_equal [ 16_000 ], @bank.captured.map(&:last)
    assert_empty @bank.held
    assert_equal [ [ "lesson_charge", expected(16_000) ] ], earnings
  end

  test "the same when the bank won't hold all of it: S$160 is owed, not S$80 taken and the rest forgotten" do
    held_unheard
    @bank.decline_with = "insufficient_funds"
    2.times { CardChargesJob.perform_now }
    assert_equal 16_000, lesson.reload.unpaid_charge.amount_cents
    assert_empty @bank.captured + @bank.held
    assert_empty earnings
  end

  test "made longer and then cancelled: the credit comes back once, and the hold for the rest is let go" do
    taken_after(minutes: 120)
    jobs
    cancel
    jobs
    assert_equal [ [ "taken_early", 60 ] ], batches.map { _1.first(2) }
    assert_equal 60, CreditBatch.where(payer: sarah).sole.left_minutes
    assert_empty @bank.held + @bank.captured
    assert_no_match(/already taken/, page.intro)
  end

  # The credit pays for its hour and the card for the other, as before the lesson was called off. The money taken early
  # never turns back into the payment for both hours.
  def assert_paid_in_two
    assert_equal [ 8000 ], @bank.captured.map(&:last)
    assert_equal [ [ "lesson_charge", expected(8000) ], [ "package_credit_used", expected(8000) ] ], earnings.sort
    assert_equal [ [ "taken_early", 60 ] ], batches.map { _1.first(2) }
    assert_equal [ [ "charged", 8000 ], [ "credited", 8000 ] ], lesson.card_payments.where.not(status: "released").pluck(:status, :charged_cents).sort
  end

  test "made longer, cancelled free and booked again, as when a holiday is removed: paid in two parts still" do
    taken_after(minutes: 120)
    jobs
    cancel
    jobs
    book_again
    assert_equal 60, lesson.reload.reserved_credit_minutes
    jobs
    assert_equal [ 8000 ], @bank.held.map(&:last)
    finish
    assert_paid_in_two
  end

  test "made longer, cancelled as the coach didn't show up, and charged after all by HiCoach: paid in two parts still" do
    taken_after(minutes: 120)
    jobs
    travel_to lesson.starts_at + 30.minutes
    NoShows::Report.new(sarah, lesson, now: Time.current).call
    NoShows::Answer.new(lesson.reload, agree: true, now: Time.current).call
    assert_equal [ "cancelled", "coach_no_show" ], [ lesson.reload.status, lesson.cancellation.reason ]
    jobs
    travel_to lesson.ends_at + 1.day
    CoachLock.with(daniel) { Disagreements::ChargeAfterAll.new(lesson.reload, now: Time.current).call }
    jobs
    lesson.reload
    assert_paid_in_two
  end

  # Joshua, 23 Dec 2026: a lesson's money is its month's, and a late cancellation's is the day's it was cancelled.
  { "given in January, made longer" => [ "2027-01-01 10:00", 120, nil, [ 0, 16_000 ] ],
    "given from 11:00 pm on 31 December, made longer, and charged in January" => [ "2026-12-31 23:00", 120, nil, [ 16_000, 0 ] ],
    "given from 11:00 pm on 31 December, and charged in January" => [ "2026-12-31 23:00", 60, nil, [ 8000, 0 ] ],
    "for January, cancelled late in December" => [ "2027-01-01 10:00", 60, "2026-12-31 22:00", [ 8000, 0 ] ],
    "for January, made longer, and cancelled late in December" => [ "2027-01-01 10:00", 120, "2026-12-31 22:00", [ 16_000, 0 ] ] }.each do |how, (start, minutes, cancelled, paid)|
    test "taken in December for a lesson #{how}: it counts in one year, the same everywhere" do
      travel_to t("2026-12-30 09:00")
      lesson(starts_at: t(start))
      minutes == 60 ? taken : taken_after(minutes: minutes)
      jobs
      cancelled ? cancel(at: t(cancelled)) : finish
      jobs
      assert_equal cancelled ? "cancelled" : "completed", lesson.reload.status
      assert_equal minutes == 60 ? 1 : 2, earnings.size, "the credit's part and the card's"
      travel_to t("2027-01-02 09:00")
      daniel.coach_earnings.where("lesson_id IS DISTINCT FROM ?", lesson.id).delete_all

      received = paid.map { _1 / 8000 * expected(8000) }
      # A year before the first money isn't offered.
      statements = [ 2026, 2027 ].map { |year| Coach::IncomeStatement.new(daniel, year: year).then { _1 if _1.year == year } }
      assert_equal paid.zip(received), statements.map { [ _1&.paid.to_i, _1&.received.to_i ] }, "the yearly statements"
      months = [ "2026-12-01", "2027-01-01" ].map { t("#{_1} 00:00").all_month }
      by_student = months.map { Coach::StudentEarnings.new(daniel).by_learner(range: _1) }
      assert_equal received, by_student.map { _1.fetch(lesson.learner_id, 0) }, "what each student brought"
      money = %w[2026-12 2027-01].map { Coach::MoneyPage.new(daniel, period: _1, now: Time.current).call[:headline][:line] }
      assert_equal received.map { Copy.money(_1) }, money, "Earnings"
    end
  end

  # What she paid by card for the lesson, early and at its end, and all the coach got for it.
  def paid_and_earned = [ lesson.card_payments.where(status: %w[charged credited]).sum(:charged_cents), earnings.sum(&:last) ]

  test "made longer with a promo code of the coach's: the code comes off the lesson once" do
    lesson(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: daniel, amount_off_cents: 1000))
    assert_equal 7000, taken_after(minutes: 120).charged_cents
    jobs
    assert_equal [ 8000 ], @bank.held.map(&:last)
    finish
    assert_equal [ 15_000, expected(7000) + expected(8000) ], paid_and_earned
    assert_equal paid_and_earned.last, Coach::LessonWorth.new([ lesson ]).cents(lesson)
  end

  test "made longer with a promo code, and later credit pays for the second hour: the code took S$10 off the first, so its use stays" do
    code = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, amount_off_cents: 1000)
    code.uses.create!(user: sarah, lesson: lesson(promo_code: code))
    taken_after(minutes: 120)
    Credits::TopUp.call(give_credit(sarah, 60))
    assert_equal [ 120, 0, 1 ], [ lesson.reload.reserved_credit_minutes, Lessons::Payment.new(lesson, now: Time.current).card_cents, code.uses.counted.count ]
  end

  test "made longer with a percentage of the coach's: it comes off both hours, as if the card had paid them together" do
    lesson(promo_code: PromoCode.create!(code: "HALF", coach_profile: daniel, percent_off: 50))
    taken_after(minutes: 120)
    finish
    assert_equal [ 8000, 2 * expected(4000) ], paid_and_earned
  end

  test "made longer with one of HiCoach's codes: she pays the price less the code, and the coach gets what both payments bring without it" do
    lesson(promo_code: PromoCode.create!(code: "HALF50", percent_off: 50))
    taken_after(minutes: 120)
    assert_equal 2 * (expected(8000) - expected(4000)), Lessons::Payment.new(lesson, now: Time.current).hicoach_pays_cents
    finish
    assert_equal [ 8000, 2 * expected(8000) ], paid_and_earned
    assert_equal 2 * expected(8000), Coach::LessonWorth.new([ lesson ]).cents(lesson)
    assert_equal 2 * (expected(8000) - expected(4000)), PromoCodes::HicoachPays.paid_cents(lesson)
  end

  test "made longer with one of HiCoach's codes that has taken off its most already: nothing more comes off, and the coach gets the same" do
    lesson(promo_code: PromoCode.create!(code: "ALLBUT", percent_off: 50), promo_most_cents: 4000)
    taken_after(minutes: 120)
    finish
    assert_equal [ 12_000, 2 * expected(8000) ], paid_and_earned
  end

  test "made longer with a code, cancelled free and booked again, or cancelled late: the code still comes off once" do
    lesson(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: daniel, amount_off_cents: 1000))
    taken_after(minutes: 120)
    jobs
    cancel
    jobs
    book_again
    jobs
    assert_equal [ 8000 ], @bank.held.map(&:last)
    cancel(at: lesson.starts_at - 1.hour)
    jobs
    lesson.reload
    assert_equal [ 15_000, expected(7000) + expected(8000) ], paid_and_earned
  end

  # Next to it, Marcus's lesson was that long from the start, with the same code, credit and distance charge. The same is
  # paid for both. The coach gets HiCoach's S$1 less for the one paid for in two, as without a code.
  def assert_as_long_from_the_start(paid, early:, rest:, code:, minutes: 60, credit: 0, **attributes)
    give_card(users(:marcus))
    twin, @lesson = [ [ :marcus, users(:marcus), "2026-12-17 14:00", 120 ], [ :sarah_koh, sarah, START, minutes ] ].map do |learner, payer, at, length|
      if credit.positive?
        CreditBatch.create!(payer: payer, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: credit, added_at: Time.current, expires_on: "2027-06-30")
      end
      create_confirmed(learner: learner, starts_at: t(at), ends_at: t(at) + length.minutes,
                       promo_code: PromoCode.create!(coach_profile: daniel, **code, code: "CODE#{length}"), **attributes)
    end
    assert_equal early, taken_after(minutes: 120).charged_cents
    jobs
    assert_equal [ [ rest ], [ paid ] ], [ lesson, twin ].map { _1.card_payments.where(status: "held").pluck(:amount_cents) }
    finish(at: twin.ends_at + 5.minutes)
    from_the_start = [ twin.card_payments.where(status: "charged").sum(:charged_cents), daniel.coach_earnings.where(lesson: twin).sum(:amount_cents) ]
    assert_equal [ paid, paid ], [ from_the_start.first, paid_and_earned.first ]
    assert_in_delta from_the_start.last - lesson.fee.flat_cents, paid_and_earned.last, 1, "two payments round a cent on their own"
  end

  test "made longer with a code: she pays what she would for a lesson that long from the start" do
    assert_as_long_from_the_start 15_000, early: 7000, rest: 8000, code: { amount_off_cents: 1000 }
  end

  test "the same, for a percentage of the coach's that leaves part of a cent" do
    assert_as_long_from_the_start 11_457, early: 5729, rest: 5728, code: { percent_off: 33 }, rate_cents: 8550
  end

  test "the same, for one of HiCoach's codes" do
    assert_as_long_from_the_start 8000, early: 4000, rest: 4000, code: { percent_off: 50, coach_profile: nil }
  end

  test "the same, for one of HiCoach's codes that reaches its most of S$80 with the longer lesson" do
    assert_as_long_from_the_start 16_000, early: 6000, rest: 10_000, code: { percent_off: 50, coach_profile: nil }, rate_cents: 12_000
  end

  test "the same, for 100% off by HiCoach at S$200 an hour, at its most of S$80 before and after" do
    assert_as_long_from_the_start 32_000, early: 12_000, rest: 20_000, code: { percent_off: 100, coach_profile: nil }, rate_cents: 20_000
  end

  test "the same, for 100% off by HiCoach and a distance charge, which was all her card paid" do
    assert_as_long_from_the_start 9000, early: 1000, rest: 8000, code: { percent_off: 100, coach_profile: nil }, surcharge_cents: 1000
  end

  test "the same, for package credit that pays part" do
    assert_as_long_from_the_start 11_000, early: 7000, rest: 4000, code: { amount_off_cents: 1000 }, credit: 30, minutes: 90
  end

  test "100% off by the coach, with a distance charge: the money taken still pays for all of the longer lesson" do
    lesson(promo_code: PromoCode.create!(code: "FREE", coach_profile: daniel, percent_off: 100), surcharge_cents: 1000)
    assert_equal "held", taken_after(minutes: 120).status
    finish
    assert_equal [ 1000, expected(1000) ], paid_and_earned
  end

  test "a weekly lesson made longer, this and later weeks: the code comes off each lesson once" do
    code = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, amount_off_cents: 1000)
    series = RecurringSeries.create!(coach_profile: daniel, sport: sports(:tennis), learner: learners(:sarah_koh), payer: sarah, weekday: 4, start_minute: 600,
                                     duration_minutes: 60, starts_on: Date.new(2026, 12, 17), status: "active", rate_cents: 8000, promo_code: code,
                                     **daniel.booked_settings)
    Series::Extend.new(series, now: Time.current).call
    weeks = series.lessons.order(:starts_at).first(2)
    @lesson = weeks.first
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    Admin::ChangeLesson.call(lesson, by: users(:nina), now: Time.current, reason: "She asked", minutes: 120, scope: "all_later")
    @bank.intent_becomes(intent, "SUCCEEDED")
    hear(intent)
    weeks.each do |week|
      @lesson = week.reload
      assert_equal 120, week.duration_minutes
      travel_to week.starts_at - 1.day
      jobs
      finish
      assert_equal 15_000, paid_and_earned.first
    end
  end

  test "made longer with a code, and Airwallex takes the rest early too: both pay for the lesson, or both are its two hours of credit" do
    [ :finish, :cancel ].each_with_index do |ends, i|
      travel_to t("2026-12-12 08:45") + i.hours
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00") + i.days, ends_at: t("2026-12-16 11:00") + i.days,
                                 promo_code: PromoCode.create!(code: "SUMMER1#{i}", coach_profile: daniel, amount_off_cents: 1000))
      taken_after(minutes: 120)
      rest = taken
      assert_equal [ "held", 8000, 60 ], [ rest.status, rest.charged_cents, lesson.reload.reserved_credit_minutes ]
      send(ends)
      jobs
      if ends == :finish then assert_equal [ 15_000, expected(7000) + expected(8000) ], paid_and_earned
      else assert_equal [ 60, 60 ], CreditBatch.where(payer: sarah).filter_map { _1.left_minutes.nonzero? }
      end
      assert_equal 0, LeftOverPayment.count
    end
  end

  test "what a split lesson's code took off is said whole, to her, to the coach and on HiCoach's button to charge it after all" do
    lesson(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: daniel, amount_off_cents: 1000))
    taken_after(minutes: 120)
    jobs
    payment = -> { Lessons::Payment.new(lesson, now: Time.current) }
    assert_equal "Sarah used your code SUMMER10: S$10 off.", Coach::LessonDetailLines.promo_note(payment.call)
    travel_to lesson.starts_at + 30.minutes
    NoShows::Report.new(sarah, lesson, now: Time.current).call
    NoShows::Answer.new(lesson.reload, agree: true, now: Time.current).call
    jobs
    assert_equal "Charge it after all: S$150, from Sarah's credit first, then the card",
                 Disagreements::ChargeAfterAll.new(lesson.reload, now: Time.current).label
    travel_to lesson.ends_at + 1.day
    CoachLock.with(daniel) { Disagreements::ChargeAfterAll.new(lesson.reload, now: Time.current).call }
    jobs
    lesson.reload
    assert_equal 15_000, paid_and_earned.first
    assert_includes page.send(:price_rows), [ "Promo code", "SUMMER10: S$10 off" ]
  end

  # The first payment had the distance charge in it, the longer lesson costs less than that after the code, and the card
  # pays the distance charge again. early, rest: what is taken. paid: what a lesson that long from the start costs.
  # coach: the price of each payment that the coach is paid from.
  def assert_distance_left_over(early:, rest:, paid:, left:, coach:, **attributes)
    lesson(surcharge_cents: 1000, **attributes)
    coach = coach.sum { expected(_1) }
    payment = taken_after(minutes: 120)
    assert_equal early, payment.charged_cents
    assert_equal left, early + rest - paid
    assert_left_over left, "the lesson was changed while the student was paying, and its two payments come to more than it costs"
    2.times { jobs }
    assert_equal [ rest ], @bank.held.map(&:last)
    assert_equal coach, Coach::LessonWorth.new([ lesson ]).cents(lesson)
    finish
    assert_equal [ early + rest, coach ], paid_and_earned
    assert_equal [ left, early ], [ LeftOverPayment.sole.amount_cents, payment.reload.charged_cents ]
    assert_equal 0, CardRefund.count, "nothing goes back to the card by itself"
    payment
  end

  test "made longer with the distance charge in the first payment and one of HiCoach's codes: she is owed what it is more, and the coach gets the full price" do
    payment = assert_distance_left_over(early: 1400, rest: 1000, paid: 1800, left: 600, coach: [ 8000, 1000 ],
                                        rate_cents: 4000, promo_code: PromoCode.create!(code: "NINETY", percent_off: 90))
    assert_equal [ [ "lesson_charge", expected(1000) ], [ "package_credit_used", expected(800) ], [ "promo_code", expected(8000) - expected(800) ] ], earnings.sort
    assert_equal "S$14 was taken from your card. S$8 of it is 2 h of credit with Daniel now, and pays for part of this lesson. " \
                 "HiCoach is asked to settle the other S$6.", Payments::TakenEarly.credited_line(payment)
  end

  test "the same with a code of the coach's: the coach is paid from the right price, not from what was taken" do
    assert_distance_left_over(early: 1800, rest: 1000, paid: 2600, left: 200, coach: [ 1600, 1000 ],
                              promo_code: PromoCode.create!(code: "NINETY", coach_profile: daniel, percent_off: 90))
    assert_equal [ [ "lesson_charge", expected(1000) ], [ "package_credit_used", expected(1600) ] ], earnings.sort
  end

  test "the same without a code: the part of a minute that whole minutes of credit don't hold is left over" do
    assert_distance_left_over(early: 9000, rest: 8067, paid: 17_000, left: 67, coach: [ 8933, 8067 ])
  end

  test "the same, cancelled late: the coach is paid from the right price, and what is left over stays" do
    lesson(surcharge_cents: 1000, promo_code: PromoCode.create!(code: "NINETY", coach_profile: daniel, percent_off: 90))
    taken_after(minutes: 120)
    jobs
    cancel(at: lesson.starts_at - 1.hour)
    jobs
    assert_equal [ [ "package_credit_used", expected(1600) ] ], earnings
    assert_equal 200, LeftOverPayment.sole.amount_cents
  end

  test "the distance charge grew, and her money was only that, as HiCoach's code took off the whole price: all of it is left over, and no credit comes of it" do
    lesson(surcharge_cents: 1000, promo_code: PromoCode.create!(code: "ALLOFIT", percent_off: 100))
    payment = taken_after(surcharge: 2000)
    assert_equal [ "credited", 1000 ], [ payment.reload.status, payment.charged_cents ]
    assert_left_over 1000, LeftOverPayment::IN_TWO
    assert_equal "S$10 was taken from your card. HiCoach is asked to settle it.", Payments::TakenEarly.credited_line(payment)
    2.times { jobs }
    assert_equal [ 2000 ], @bank.held.map(&:last)
    finish
    assert_empty batches
    assert_equal [ 3000, expected(10_000) ], paid_and_earned
  end

  test "credit beside the money, and a distance charge that grew: the credit pays its part still, and no credit is left of the money" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 30, added_at: Time.current, expires_on: "2027-06-30")
    lesson(surcharge_cents: 500)
    assert_equal 4500, taken_after(surcharge: 1000).charged_cents
    assert_left_over 500, LeftOverPayment::IN_TWO
    2.times { jobs }
    assert_equal [ 1000 ], @bank.held.map(&:last)
    finish
    assert_equal [ 0, 0 ], CreditBatch.where(payer: sarah).map(&:left_minutes)
    assert_equal [ 5500, expected(4000) + expected(1000) ], paid_and_earned
  end

  test "money for a distance charge that is less than a minute of the lesson pays for none of it: all of it is left over" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current, expires_on: "2027-06-30")
    lesson(surcharge_cents: 110, promo_code: PromoCode.create!(code: "TENTH", coach_profile: daniel, percent_off: 10))
    assert_equal 110, taken_after(minutes: 120).charged_cents
    assert_left_over 110, LeftOverPayment::IN_TWO
    2.times { jobs }
    assert_equal [ 7310 ], @bank.held.map(&:last)
    assert_equal 60, lesson.reload.reserved_credit_minutes
  end

  # Her second payment, for the rest, arrives once the lesson is cancelled and the credit of the first is in another lesson.
  { "S$10 off" => { code: { amount_off_cents: 1000 } },
    "one of HiCoach's codes at its most of S$80" => { code: { percent_off: 100, coach_profile: nil }, rate_cents: 20_000 } }.each do |how, attributes|
    test "both payments of a longer lesson, #{how}, and it is cancelled with the first one's credit used elsewhere at once: an hour each" do
      code = PromoCode.create!(coach_profile: daniel, **attributes[:code], code: "ONCE")
      lesson(promo_code: code, rate_cents: attributes.fetch(:rate_cents, 8000))
      other = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-18 10:00"), ends_at: t("2026-12-18 11:00"), rate_cents: lesson.rate_cents)
      taken_after(minutes: 120)
      intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
      perform_enqueued_jobs { cancel }
      assert_equal 60, other.reload.reserved_credit_minutes
      @bank.approve(intent)
      @bank.intent_becomes(intent, "SUCCEEDED")
      hear(intent)
      assert_equal [ 60, 60 ], batches.map(&:second)
      assert_equal 0, LeftOverPayment.count
    end
  end

  # Called off because the coach didn't come, and charged after all: what the button says is what she then pays.
  def charge_after_all(says:, then_run: true, then_card: "then the card")
    travel_to lesson.starts_at + 30.minutes
    NoShows::Report.new(sarah, lesson, now: Time.current).call
    NoShows::Answer.new(lesson.reload, agree: true, now: Time.current).call
    jobs
    yield if block_given?
    travel_to lesson.ends_at + 1.day
    assert_equal "Charge it after all: #{says}, from Sarah's credit first, #{then_card}", Disagreements::ChargeAfterAll.new(lesson.reload, now: Time.current).label
    CoachLock.with(daniel) { Disagreements::ChargeAfterAll.new(lesson.reload, now: Time.current).call }
    jobs if then_run
    lesson.reload
  end

  test "HiCoach's button to charge it after all, when the early money's credit is used elsewhere and she has other credit: that credit pays, and the code comes off the card" do
    lesson(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: daniel, amount_off_cents: 1000))
    taken_after(minutes: 120)
    charge_after_all(says: "S$150") do
      other = create_confirmed(learner: :sarah_koh, starts_at: lesson.starts_at + 3.days, ends_at: lesson.ends_at + 3.days - 1.hour)
      assert_equal 60, other.reload.reserved_credit_minutes
      CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current, expires_on: "2027-06-30")
    end
    assert_equal [ 60, [ 7000 ] ], [ lesson.reserved_credit_minutes, @bank.captured.map(&:last) ]
  end

  test "the same, when other credit goes first: only what the lesson takes of the early money's credit counts as paid by card" do
    lesson(promo_code: PromoCode.create!(code: "HALF", coach_profile: daniel, percent_off: 50))
    taken_after(minutes: 120)
    charge_after_all(says: "S$120") do
      CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current, expires_on: "2027-06-30")
    end
    assert_equal [ 120, [] ], [ lesson.reserved_credit_minutes, @bank.captured ]
  end

  test "money taken early for a lesson never made longer is its payment again when HiCoach charges it after all, and the button says so" do
    lesson(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: daniel, amount_off_cents: 1000))
    taken
    charge_after_all(says: "S$70")
    assert_equal [ [ [ "charged", 7000 ] ], [ 7000, expected(7000) ] ], [ lesson.card_payments.pluck(:status, :charged_cents), paid_and_earned ]
  end

  # The trip was made after all, so the card pays for it again. Her credit pays for the hour, and the code came off it before.
  { nil => "S$90", 50 => "S$50" }.each do |off, says|
    test "the distance charge went back when Daniel didn't come, and HiCoach charges the lesson after all: the card pays only the trip#{', with a code too' if off}" do
      code = PromoCode.create!(code: "HALF", coach_profile: daniel, percent_off: off) if off
      lesson(surcharge_cents: 1000, surcharge_km: 12, promo_code: code)
      taken
      charge_after_all(says: says) { assert_equal [ 1000, 1 ], [ CardRefund.sole.amount_cents, batches.size ] }
      assert_equal [ 60, [ 1000 ], 1 ], [ lesson.reserved_credit_minutes, @bank.captured.map(&:last), CardRefund.count ]
      assert_equal 0, CreditBatch.where(payer: sarah).sum(&:left_minutes)
    end
  end

  test "charged after all, the credit her early money became is the lesson's from that moment: another booking can't take it before the card is asked" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    taken
    charge_after_all(says: "S$90", then_run: false)
    assert_equal 60, lesson.reserved_credit_minutes
    other = create_confirmed(learner: :sarah_koh, starts_at: lesson.starts_at + 3.days, ends_at: lesson.ends_at + 3.days)
    jobs
    assert_equal [ 0, [ 1000 ] ], [ other.reload.reserved_credit_minutes, @bank.captured.map(&:last) ]
  end

  test "charged after all with an hour of other credit since: that hour or the early money's pays for the lesson, and the card is asked for the trip" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    taken
    charge_after_all(says: "S$90") do
      CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current, expires_on: "2027-06-30")
    end
    assert_equal [ "completed", [ 1000 ], 60, false ],
                 [ lesson.status, @bank.captured.map(&:last), CreditUse.where(lesson: lesson, status: "used").sum(:minutes), UnpaidCharge.exists?(lesson: lesson) ]
  end

  test "her account is switched off and the distance charge went back: staff read before and after that S$10 can't be charged" do
    lesson(surcharge_cents: 1000, surcharge_km: 12)
    taken
    charge = -> { Disagreements::ChargeAfterAll.new(lesson.reload, now: Time.current) }
    charge_after_all(says: "S$90", then_card: "then the card once the account is on again") do
      sarah.update!(switched_off_at: Time.current)
      assert_equal 1000, charge.call.not_charged_cents
    end
    assert_equal [ 1000, [], 60 ], [ charge.call.not_charged_cents, @bank.captured, lesson.reserved_credit_minutes ]
  end

  # 30 min of her credit, and the card for the other half. Both come back when Daniel doesn't show up.
  def half_by_credit(**attributes)
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 30, added_at: Time.current, expires_on: "2027-06-30")
    lesson(**attributes)
    taken
  end

  test "money taken early whose credit is in another lesson since, charged after all: the card pays, and each payment is said for what it is" do
    taken
    page = -> { Disagreements::GiveBack.new(Lesson.find(lesson.id), now: Time.current).problem }
    charge_after_all(says: "S$80") do
      assert_equal "The S$80 already taken from Sarah's card came back as 1 h of credit for booked or new lessons with Daniel. So there is nothing to give back.", page.()
      create_confirmed(learner: :sarah_koh, starts_at: lesson.starts_at + 3.days, ends_at: lesson.ends_at + 3.days)
    end
    assert_equal [ 8000 ], @bank.captured.map(&:last)
    theirs = Student::PaymentLine.new(Lesson.find(lesson.id), sarah)
    assert_equal [ "S$80 charged to your card, S$80 taken before the lesson came back as 1 h of credit", "S$80" ], [ theirs.call, theirs.short ]
    assert_equal "S$80 charged to Sarah's card, S$80 taken before the lesson came back as 1 h of credit",
                 Coach::LessonDetails.new(daniel, Lesson.find(lesson.id), now: Time.current).call.dig(:payment, :line)
  end

  test "money taken early beside credit that is in another lesson since, charged after all: the money pays its half, and the card the other" do
    half_by_credit
    charge_after_all(says: "S$80") do
      create_confirmed(learner: :sarah_koh, starts_at: lesson.starts_at + 3.days, ends_at: lesson.starts_at + 3.days + 30.minutes)
      assert_equal [ 0, 30 ], CreditBatch.where(payer: sarah).order(:added_at).map(&:left_minutes)
    end
    assert_equal [ [ [ "taken_early", 30, "used" ] ], [ 4000 ], [ 8000, 2 * expected(4000) ] ],
                 [ lesson.credit_uses.map { [ _1.credit_batch.source, _1.minutes, _1.status ] }, @bank.captured.map(&:last), paid_and_earned ]
  end

  # The place changed while her bank's screen was open, so the lesson has no distance charge, and the money had one.
  { 1000 => 5000, 3000 => 7000 }.each do |distance, taken|
    test "the same, and the S$#{distance / 100} distance charge in it went back: only what is still there pays, and the card pays the other half in full" do
      CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 30, added_at: Time.current, expires_on: "2027-06-30")
      lesson(surcharge_cents: distance, surcharge_km: 12)
      taken_after(surcharge: 0)
      assert_equal taken, lesson.card_payments.sole.charged_cents
      charge_after_all(says: "S$80") do
        create_confirmed(learner: :sarah_koh, starts_at: lesson.starts_at + 3.days, ends_at: lesson.starts_at + 3.days + 30.minutes)
      end
      assert_equal [ [ [ "taken_early", 30, "used" ] ], [ 4000 ], [ distance ], [ 8000 + distance, 2 * expected(4000) ] ],
                   [ lesson.credit_uses.map { [ _1.credit_batch.source, _1.minutes, _1.status ] }, @bank.captured.map(&:last), CardRefund.pluck(:amount_cents), paid_and_earned ]
    end
  end

  test "the same with a code and new credit since: the money pays its half again, and the button counts the code" do
    half_by_credit(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: daniel, amount_off_cents: 1000))
    charge_after_all(says: "S$70") do
      CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current, expires_on: "2027-06-30")
    end
    assert_equal [ 30, [ [ "charged", 3000 ] ], [ 3000, expected(3000) ], [] ],
                 [ lesson.reserved_credit_minutes, lesson.card_payments.pluck(:status, :charged_cents), paid_and_earned, @bank.captured ]
  end

  test "both parts of a lesson made longer were taken early, charged after all: they pay for it again, and the card nothing more" do
    taken_after(minutes: 120)
    taken
    charge_after_all(says: "S$160")
    assert_equal [ [ 16_000, 2 * expected(8000) ], [], 0 ], [ paid_and_earned, @bank.captured, CreditBatch.where(payer: sarah).sum(&:left_minutes) ]
  end

  def account_off = Admin::AccountSwitches.off(sarah, reason: "Asked to be shut out", by: users(:nina), now: Time.current)
  def not_charged = SwitchedOff.not_charged(sarah, now: Time.current).map { _1[:cents] }

  # Daniel doesn't show up, and later her account is switched off. The block is what comes in between.
  def no_show_then_account_off
    travel_to lesson.starts_at + 30.minutes
    NoShows::Report.new(sarah, lesson, now: Time.current).call
    NoShows::Answer.new(lesson.reload, agree: true, now: Time.current).call
    jobs
    yield if block_given?
    account_off
    travel_to lesson.ends_at + 2.days
  end

  def after_all = Disagreements::ChargeAfterAll.new(Lesson.find(lesson.id), now: Time.current)

  test "her account is off when staff charge it after all: the money taken early pays, so nothing waits and HiCoach needn't pay Daniel" do
    taken
    no_show_then_account_off
    assert_equal [ "Charge it after all: S$80, from Sarah's credit first, then the card", nil ], [ after_all.label, after_all.note ]
    CoachLock.with(daniel) { after_all.call }
    assert_equal [ nil, [], "confirmed" ], [ after_all.not_charged_line, not_charged, lesson.reload.status ]
    jobs
    assert_equal [ [ 8000, expected(8000) ], "completed" ], [ paid_and_earned, lesson.reload.status ]
    assert_nothing_more_asked
  end

  test "her account is off and the money taken early pays only half: staff read that the other S$40 waits" do
    half_by_credit
    no_show_then_account_off do
      other = create_confirmed(learner: :sarah_koh, starts_at: lesson.starts_at + 1.day, ends_at: lesson.starts_at + 1.day + 30.minutes)
      travel_to other.ends_at + 5.minutes
      jobs
    end
    assert_match "so S$40 can't be charged now", after_all.note
    CoachLock.with(daniel) { after_all.call }
    jobs
    assert_match "S$40 isn't charged, because Sarah's account is switched off. HiCoach can pay Daniel", after_all.not_charged_line
    assert_equal [ [ 4000 ], "confirmed" ], [ not_charged, lesson.reload.status ]
  end

  test "taught, and her account switched off before the money pays for it: it isn't listed as not charged" do
    taken
    travel_to lesson.ends_at + 1.minute
    account_off
    assert_empty not_charged
    jobs
    assert_equal [ 8000, expected(8000) ], paid_and_earned
  end

  # Half of S$80 an hour with the code. Her 30 min of credit end on the day of the lesson, a day before HiCoach decides.
  def beside_credit_that_ends
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 30, added_at: Time.current, expires_on: "2026-12-17")
    lesson(promo_code: PromoCode.create!(code: "HALF", coach_profile: daniel, percent_off: 50))
    assert_equal 30, lesson.reload.reserved_credit_minutes
  end

  test "money taken early beside credit that is past its last day since, charged after all: both pay their part again, and nothing twice" do
    beside_credit_that_ends
    taken
    charge_after_all(says: "S$60")
    assert_equal [ [ [ "waiver", 30, "used" ] ], [ [ "charged", 2000 ] ], [ 2000, expected(2000) ], [] ],
                 [ lesson.credit_uses.map { [ _1.credit_batch.source, _1.minutes, _1.status ] }, lesson.card_payments.pluck(:status, :charged_cents), paid_and_earned, @bank.captured ]
  end

  test "the same, made longer in between: that credit, the early money's and the card each pay their part once" do
    beside_credit_that_ends
    taken_after(minutes: 120)
    charge_after_all(says: "S$100")
    assert_equal [ [ [ "taken_early", 30, "used" ], [ "waiver", 30, "used" ] ], [ [ "charged", 4000 ], [ "credited", 2000 ] ], [ 6000, expected(2000) + expected(4000) ] ],
                 [ lesson.credit_uses.map { [ _1.credit_batch.source, _1.minutes, _1.status ] }.sort, lesson.card_payments.where.not(charged_cents: nil).pluck(:status, :charged_cents).sort, paid_and_earned ]
  end

  test "a distance charge that came while her bank's screen was open: the money pays for the lesson, and the card for the distance" do
    taken_after(surcharge: 1000)
    assert_equal 60, lesson.reserved_credit_minutes
    jobs
    assert_equal [ 1000 ], @bank.held.map(&:last)
  end

  # Sarah's place in a class, and her payment for it, open at the bank.
  def place_at_the_bank
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    [ group_class, place, Payments::ClassApproval.new(place, sarah, now: Time.current).start.fetch(:intent_id) ]
  end

  test "money taken for a place, left to staff and heard of again while nothing is owed for the place, stays staff's" do
    _, place, intent = place_at_the_bank
    place.update!(status: "cancelled", cancelled_at: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    hear(intent)
    place.card_payments.sole.left_to_staff!(now: Time.current)
    hear(intent)
    assert_equal "released", place.card_payments.sole.status
    assert_left_over place.card_payments.sole.amount_cents, LeftOverPayment::ONLY_HELD
  end

  test "a place in a class given up while the bank's screen was open has no credit to give back: staff are told, and all of the money goes back to her card" do
    group_class, place, intent = place_at_the_bank
    place.update!(status: "cancelled", cancelled_at: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    logged = []
    Rails.logger.stub(:error, ->(line) { logged << line }) { hear(intent) }
    assert_equal "needs_action", CardPayment.find_by!(intent_id: intent).status
    assert_equal 1, logged.grep(/took #{place.card_payments.sole.amount_cents} cents.*only to be held/).size
    2.times { hear(intent) }
    assert_left_over place.card_payments.sole.amount_cents, "nothing was owed for it: the money was only to be held"
    assert_empty batches

    # Airwallex can't let go what it has taken, so it isn't asked to: all of it is sent back, once (M127).
    asked = 0
    @bank.define_singleton_method(:release) { |id| (asked += 1) && super(id) }
    2.times { ClassPaymentsJob.perform_now }
    assert_equal [ 0, "returned" ], [ asked, place.card_payments.sole.status ]
    assert_equal [ place.card_payments.sole.amount_cents ], CardRefund.pluck(:amount_cents)
    assert_empty batches
  end

  # Sarah's place in a class of two that is over: S$80 was taken before it, S$50 is owed. Heard of only before it was owed.
  # It went to staff, as it did before such money paid for the place (Payments::TakenEarly.keeps?).
  def owed_after_taken
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Clinic", rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    group_class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
    intent = Payments::ClassApproval.new(place, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::TakenEarly.stub(:keeps?, false) { hear(intent) }
    travel_to group_class.ends_at + 1.minute
    ClassPaymentsJob.perform_now
    UnpaidCharge.find_by!(group_class_place: place)
  end

  def earned_for(owed) = daniel.coach_earnings.where(group_class_place: owed.group_class_place).pluck(:amount_cents)

  test "a class owed for though its money was taken before it: paying uses that money, whoever presses first" do
    owed = owed_after_taken
    assert_equal [ 5000, false ], [ owed.amount_cents, owed.paid? ]
    presses = { "Pay now" => ->(owed) { Payments::Unpaid.settle(owed, now: Time.current) },
                "Paid to HiCoach" => ->(owed) { Payments::Unpaid.mark_paid(owed, to: "hicoach", by: approver, now: Time.current) } }
    presses.each do |button, press|
      ActiveRecord::Base.transaction do
        owed = UnpaidCharge.find(owed.id)
        begin
          press.call(owed)
        rescue Admin::Refused => e
          assert_equal "That class is paid already.", e.message, button
        end
        assert owed.reload.paid?, button
        assert_equal [ [ "charged", 8000 ] ], owed.group_class_place.card_payments.pluck(:status, :charged_cents), button
        assert_equal [ [ 3000 ], 0 ], [ owed.group_class_place.card_payments.sole.card_refunds.pluck(:amount_cents), LeftOverPayment.count ], button
        assert_equal [ 4720 ], earned_for(owed), button
        assert_empty @bank.captured
        raise ActiveRecord::Rollback
      end
    end
  end

  # S$80 was taken for Sarah's place before the class; she gave it up and took it again, the new hold was lost, and the
  # class is over. by: who took it again.
  def owed_after_taken_again(by: sarah)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Clinic", rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    intent = Payments::ClassApproval.new(place, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.intent_becomes(intent, "SUCCEEDED")
    hear(intent)
    place.update!(status: "cancelled", cancelled_at: Time.current)
    place.update!(status: "confirmed", cancelled_at: nil, payer: by)
    assert_equal [ "released", nil ], CardPayment.find_by!(intent_id: intent).then { [ _1.status, _1.left_over_payment.settled_at ] }
    travel_to group_class.ends_at + 1.minute
    UnpaidCharge.create!(group_class_place: place, payer: by, amount_cents: 8000, reason: "card_declined")
  end

  test "a place given up and taken again, and owed for: the money taken for it the first time pays, whatever is pressed" do
    owed = owed_after_taken_again
    presses = { "Pay now" => -> { Payments::Unpaid.settle(owed, now: Time.current) },
                "Paid to HiCoach" => -> { assert_raises(Admin::Refused) { Payments::Unpaid.mark_paid(owed, to: "hicoach", by: approver, now: Time.current) } },
                "her bank's screen" => lambda {
                  refused = assert_raises(Requests::Refused) { Payments::ClassApproval.new(owed.group_class_place, sarah, now: Time.current).start }
                  assert_equal "Your payment went through: this class is paid.", refused.message
                } }
    presses.each do |button, press|
      ActiveRecord::Base.transaction do
        owed = UnpaidCharge.find(owed.id)
        press.call
        assert owed.reload.paid?, button
        assert_equal [ [ "charged", 8000 ] ], CardPayment.where(group_class_place: owed.group_class_place).pluck(:status, :charged_cents), button
        assert_equal [ 0, [ 7612 ] ], [ LeftOverPayment.count, earned_for(owed) ], button
        assert_empty @bank.captured, button
        raise ActiveRecord::Rollback
      end
    end
  end

  test "Airwallex's message about the money taken the first time, while her bank's screen is open again: nothing changes until the next press" do
    owed = owed_after_taken_again
    first = CardPayment.sole
    # Her bank's screen was opened for what she owes before HiCoach had the first money on its list.
    CardPayment.create!(group_class_place: owed.group_class_place, payer: sarah, payment_card: first.payment_card, status: "needs_action",
                        amount_cents: 8000, intent_id: @bank.start_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 8000, order_id: "class-2").intent_id)
    hear(first.intent_id)
    assert_equal [ false, "released", nil ], [ owed.reload.paid?, first.reload.status, first.left_over_payment.settled_at ]

    Payments::Unpaid.settle(owed, now: Time.current)
    assert_equal [ true, "charged", [ 7612 ] ], [ owed.reload.paid?, first.reload.status, earned_for(owed) ]
    assert_equal %w[charged released], owed.group_class_place.card_payments.pluck(:status).sort
    assert_equal [ [], 0 ], [ @bank.captured, LeftOverPayment.count ]
  end

  test "once staff have settled the money taken the first time, or when somebody else took the place again, it pays for nothing" do
    { "settled" => sarah, "the other parent's" => users(:lisa) }.each do |how, payer|
      ActiveRecord::Base.transaction do
        give_card(payer) unless payer.payment_cards.active.exists?
        owed = owed_after_taken_again(by: payer)
        LeftOverPayment.sole.update!(settled_at: Time.current) if payer == sarah
        captured = @bank.captured.size
        Payments::Unpaid.settle(owed, now: Time.current)
        assert_equal [ [ payer, "charged" ], [ sarah, "released" ] ],
                     CardPayment.where(group_class_place: owed.group_class_place).order(:status).map { [ _1.payer, _1.status ] }, how
        assert_equal [ 8000 ], @bank.captured.drop(captured).map(&:last), how
        assert_equal [ [ 8000, payer == sarah ] ], LeftOverPayment.all.map { [ _1.amount_cents, _1.settled? ] }, how
        raise ActiveRecord::Rollback
      end
      travel_to t("2026-12-12 10:00")
    end
  end

  test "staff press Paid to the coach for a class or a lesson the bank's money pays: they read that the coach may have to give cash back" do
    back = ->(amount) { "#{amount} from Sarah's card pays for it. If the coach has the cash too, ask them to give it back to Sarah." }
    owed = owed_after_taken
    press = ->(charge) { assert_raises(Admin::Refused) { Payments::Unpaid.mark_paid(charge, to: "coach", by: approver, now: Time.current) }.message }
    assert_equal "That class is paid already. #{back.call("S$50")}", press.call(owed)
    assert_equal [ 4720 ], earned_for(owed)

    travel_to t("2026-12-14 09:00")
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-13 10:00"), ends_at: t("2026-12-13 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    @bank.intent_becomes(Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id), "SUCCEEDED")
    assert_equal "That lesson is paid already. #{back.call("S$80")}", press.call(owed)

    # Paid outside the app: no card paid it, so there is no more to say.
    lesson.card_payments.update_all(status: "released")
    assert_equal "That lesson is paid already.", press.call(owed.reload)
  end

  test "a lesson owed for, whose approval the bank took the money at unheard: starting again pays it and asks for no second payment" do
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-13 10:00"), ends_at: t("2026-12-13 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    start = -> { Payments::Approval.new(Lesson.find(lesson.id), sarah, now: Time.current).start }
    @bank.intent_becomes(start.call.fetch(:intent_id), "SUCCEEDED")
    refused = assert_raises(Requests::Refused, &start)
    assert_equal [ "nothing_to_approve", "S$80 paid. Thank you." ], [ refused.code, refused.message ]
    assert owed.reload.paid?
    assert_equal [ [ "charged", 8000 ] ], lesson.card_payments.pluck(:status, :charged_cents)
  end

  test "a lesson ahead whose approval the bank took the money at unheard: starting again asks for no second payment" do
    start = -> { Payments::Approval.new(Lesson.find(lesson.id), sarah, now: Time.current).start }
    @bank.intent_becomes(start.call.fetch(:intent_id), "SUCCEEDED")
    assert_equal "nothing_to_approve", assert_raises(Requests::Refused, &start).code
    assert_equal [ [ "held", 8000 ] ], lesson.card_payments.pluck(:status, :charged_cents)
  end

  # An amount HiCoach didn't ask for pays for nothing by itself: staff look at it first.
  test "while staff still have that money to settle, Pay now takes nothing more" do
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-13 10:00"), ends_at: t("2026-12-13 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.stub(:intent, @bank.intent(intent).with(amount_cents: 5000)) do
      2.times { assert_raises(Payments::Unavailable) { Payments::Unpaid.settle(owed.reload, now: Time.current) } }
    end
    assert_equal [ 5000, nil ], LeftOverPayment.sole.then { [ _1.amount_cents, _1.settled_at ] }
    assert_equal [ intent ], lesson.card_payments.pluck(:intent_id)
    assert_empty @bank.captured
    assert_not owed.reload.paid?
  end

  test "a place given up while the bank's screen was open, then taken, and no message comes: the next run records it, and it goes back to the card, once" do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Clinic", rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    intent = Payments::ClassApproval.new(place, sarah, now: Time.current).start.fetch(:intent_id)
    place.update!(status: "cancelled", cancelled_at: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    2.times { ClassPaymentsJob.perform_now }
    assert_left_over 8000, "nothing was owed for it: the money was only to be held"
    assert_equal [ "returned", 8000 ], [ place.card_payments.sole.status, CardRefund.sole.amount_cents ]
  end

  test "once staff have settled that money, what is owed is paid another way, once" do
    owed = owed_after_taken
    LeftOverPayment.sole.update!(settled_at: Time.current)
    ActiveRecord::Base.transaction do
      Payments::Unpaid.mark_paid(owed, to: "hicoach", by: approver, now: Time.current)
      assert_equal [ true, [ 4720 ] ], [ owed.reload.paid?, earned_for(owed) ]
      raise ActiveRecord::Rollback
    end

    2.times { Payments::Unpaid.settle(owed.reload, now: Time.current) unless owed.reload.paid? }
    assert_equal [ true, [ 4720 ] ], [ owed.reload.paid?, earned_for(owed) ]
    assert_equal [ 5000 ], @bank.captured.map(&:last)
    assert_equal [ [ "charged", 5000 ], [ "released", nil ] ], owed.group_class_place.card_payments.order(:status).pluck(:status, :charged_cents)
  end

  def approver
    StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true) unless StaffMember.approves_payouts?(users(:lisa))
    users(:lisa)
  end

  # The jobs were stopped from before the deadline until the class was over, with the bank's screen still open for the most
  # the place could cost.
  test "a class that ended for less than the bank's screen asked: what is owed is paid from it, and the rest goes back to the card" do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Clinic", rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    group_class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
    intent = Payments::ClassApproval.new(place, sarah, now: Time.current).start.fetch(:intent_id)
    travel_to group_class.ends_at + 1.minute
    ClassPaymentsJob.perform_now
    owed = UnpaidCharge.find_by!(group_class_place: place)
    assert_equal 5000, owed.amount_cents

    # Heard of before the class was settled, all of it was left over. Staff have already sent it back in one case.
    early = LeftOverPayment.record(place.card_payments.sole, 8000, "nothing was owed for it: the money was only to be held")
    @bank.intent_becomes(intent, "SUCCEEDED")
    early.update!(settled_at: Time.current)
    hear(intent)
    assert_not owed.reload.paid?
    assert_empty daniel.coach_earnings.where(group_class_place: place)
    early.update!(settled_at: nil)

    @bank.intent_becomes(intent, "SUCCEEDED")
    2.times { hear(intent) }
    assert owed.reload.paid?
    payment = place.card_payments.sole
    assert_equal [ "charged", 8000 ], [ payment.status, payment.charged_cents ]
    assert_equal [ [ 3000 ], 0 ], [ payment.card_refunds.pluck(:amount_cents), LeftOverPayment.count ]
    assert_equal [ [ "class_charge", place.fee.coach_receives_cents(5000) ] ],
                 daniel.coach_earnings.where(group_class_place: place).pluck(:source, :amount_cents)
  end
end

# Staff's pages of money taken early that is credit now: the removed coach's, the disputes' and the evidence.
class PaymentsTakenEarlyAdminTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  test "the coach's removal, the Disputes page and the evidence name it for what it is" do
    travel_to t("2026-12-14 09:00")
    sarah, daniel = users(:sarah_koh), coach_profiles(:daniel)
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
    payment = CardPayment.create!(lesson: lesson, payer: sarah, payment_card: give_card(sarah), status: "held", amount_cents: 8000, charged_cents: 8000,
                                  intent_id: "int_early", held_at: Time.current, taken_early_at: Time.current)
    Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
    purchase = PackagePurchase.sole
    sign_in_approver

    get admin_coach_path(daniel)
    assert_includes css_select("#pay-back").text.squish, "Sarah Koh 1 h of tennis credit for S$80, paid before a cancelled lesson"

    dispute = CardDispute.create!(airwallex_id: "dst_9", package_purchase: purchase, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                                  amount_cents: 8000, opened_at: Time.current)
    get admin_disputes_path
    assert_includes css_select("table").text.squish, "1 h of tennis credit, paid Mon 14 Dec 2026"
    get evidence_admin_dispute_path(dispute)
    assert_response :ok
    text = css_select("main").text.squish
    assert_includes text, "Evidence for a disputed payment"
    assert_includes text, "The lesson on Thu 17 Dec 2026, 10:00 am, which didn't go ahead. The student got 1 h of tennis credit for it"

    get admin_student_path(sarah)
    assert_response :ok
    get admin_lesson_path(payment.lesson)
    assert_includes response.body, "Taken from the card before the lesson"
  end
end
