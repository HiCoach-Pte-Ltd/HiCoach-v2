require "test_helper"

# What HiCoach still holds of a payment pays first when the bank takes money (M148), and when HiCoach refunds some for the
# bank's enquiry (M250). Only what is more comes off the coach.
class PaymentsHeldMoneyAndEnquiriesTest < ActiveSupport::TestCase
  setup do
    travel_to t("2026-12-12 08:45")
    give_card(sarah)
    @bank = Payments.gateway = Payments::Fake.new
    @staff = User.create!(name: "Ann", email: "ann@hicoach.app", password: "correct horse battery")
    StaffMember.create!(email: @staff.email, user: @staff, approves_payouts: true)
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def payment = CardPayment.find_by!(intent_id: @intent)
  # What the coach has of this payment, after all that came off again.
  def coach_has = daniel.coach_earnings.where(payment.lesson_id ? { lesson_id: payment.lesson_id } : { group_class_place_id: payment.group_class_place_id }).sum(:amount_cents)

  def bank_says(stage, status, cents, id: "dst_1")
    @bank.dispute_becomes(id, intent_id: @intent, stage: stage, status: status, amount_cents: cents)
    Payments::Chargeback.new(id, now: Time.current).call
  end

  # HiCoach accepts the enquiry, refunds it in Airwallex's web app, and staff record that.
  def refunded_for_enquiry(cents, id: "dst_1", asked: cents)
    bank_says("RFI", "ACCEPTED", asked, id: id)
    travel 30.minutes
    refund = @bank.refund_in_web_app(@intent, cents, state: "ACCEPTED")
    Payments::Chargeback.new(id, now: Time.current).record_refund([ refund ], by: @staff)
    CardDispute.find_by!(airwallex_id: id)
  end

  def note(dispute) = Payments::Chargeback.note(CardDispute.find(dispute.id))
  def why_not(refund) = Payments::Chargeback.why_no_refund(CardRefund.find(refund.id))
  def held_words(sum) = "#{sum} comes from what HiCoach still held of this payment, so don't give that back again"

  # S$160 taken for two hours that became one: S$80 pays for the lesson, and S$80 is still with HiCoach.
  def shorter_lesson
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 12:00"))
    @intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    Admin::ChangeLesson.call(lesson, by: users(:nina), now: Time.current, reason: "She asked", minutes: 60)
    @bank.approve(@intent)
    @bank.intent_becomes(@intent, "SUCCEEDED")
    @bank.captured << [ @intent, 16_000 ]
    Payments::Approval.new(lesson.reload, sarah, now: Time.current).finish(@intent)
    travel_to lesson.reload.ends_at + 5.minutes
    [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
    assert_equal 8000, payment.left_over_payment.amount_cents
    coach_has
  end

  # S$80 taken for a class that costs S$50: S$30 is to go back when it ends, and waits for the bank's enquiry.
  def class_with_30_held(asked:)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Clinic", rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    group_class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
    @intent = Payments::ClassApproval.new(place, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.approve(@intent)
    @bank.intent_becomes(@intent, "SUCCEEDED")
    @bank.captured << [ @intent, 8000 ]
    2.times { Payments::Sync.new(payment, now: Time.current).call }
    bank_says("RFI", "REQUIRES_RESPONSE", asked)
    travel_to group_class.ends_at + 1.minute
    2.times { [ ClassPaymentsJob, CardRefundsJob ].each(&:perform_now) }
    assert_equal [ [ 3000, "failed" ] ], payment.card_refunds.pluck(:amount_cents, :status)
    assert_equal 4720, coach_has
    travel 1.hour
  end

  # Sarah reports the class, and staff give back 15 minutes of it, S$12.50 off the coach. That refund fails too.
  def staff_gave_back
    place = payment.group_class_place
    Disagreements::Write.new(place, user: sarah, side: "student", text: "It ended early.", now: Time.current).call
    choice = Disagreements::Decide.choices(place.reload.disagreement, now: Time.current).find { |label, _| label.start_with?("Give back 15 min") }.last
    Disagreements::Decide.new(place.disagreement, choice: choice, decision: "It ended early.", by: @staff, now: Time.current).call
    3.times { CardRefundsJob.perform_now }
    CardRefund.where.not(amount_cents: 3000).sole.tap { assert_equal [ 1250, "failed", 3470 ], [ _1.amount_cents, _1.status, coach_has ] }
  end

  # Of what HiCoach held: what it refunded for enquiries, and what the bank took.
  def refunded = Payments::Chargeback.enquiries_from_held(payment)
  def bank_took = LeftOverPayment.find(payment.left_over_payment.id).bank_took_cents

  # What is refunded for the enquiry => what comes off the coach, with S$80 still with HiCoach.
  { 3000 => 0, 8000 => 0, 10_000 => 2000, 16_000 => 8000 }.each do |cents, off|
    test "a lesson made shorter: a refund of #{cents} cents for the enquiry takes #{off} off the coach, and the rest from the S$80 HiCoach holds" do
      had = shorter_lesson
      dispute = refunded_for_enquiry(cents)
      from_held = cents - off
      assert_equal [ had - off, off, 0, from_held ], [ coach_has, dispute.taken_cents, bank_took, refunded ]
      assert_includes note(dispute), held_words(Copy.money(from_held))
      left = LeftOverPayment.find(payment.left_over_payment.id)
      assert_equal "HiCoach refunded #{Copy.money(from_held)} of it for the bank's enquiry: don't give that to the student again", left.gone_note
      line = Student::LessonPage.new(Lesson.find(payment.lesson_id), sarah, now: Time.current).payment_line
      assert_equal from_held < 8000, line.include?("HiCoach is asked to settle"), line
      assert_includes line, "S$50" if from_held == 3000
    end
  end

  test "two enquiries, S$30 and S$70: S$80 is from what HiCoach holds, and S$20 off the coach" do
    had = shorter_lesson
    refunded_for_enquiry(3000)
    travel 1.hour
    refunded_for_enquiry(7000, id: "dst_2")
    assert_equal [ had - 2000, 8000 ], [ coach_has, refunded ]
  end

  # Staff give her the other S$50 by hand, so nothing is held any more. What was refunded before that stays HiCoach's to pay.
  %w[dst_1 dst_2].each do |id|
    test "S$30 refunded, the other S$50 settled by hand, then S$20 more refunded (#{id}): only that S$20 is off the coach" do
      had = shorter_lesson
      refunded_for_enquiry(3000, asked: 16_000)
      travel 1.hour
      payment.left_over_payment.settle(by: @staff)
      travel 1.hour
      refunded_for_enquiry(2000, id: id, asked: 16_000)
      assert_equal [ had - 2000, 3000 ], [ coach_has, refunded ]
    end
  end

  test "all S$80 settled by hand before the refund for the enquiry is recorded: that refund is the coach's" do
    had = shorter_lesson
    payment.left_over_payment.settle(by: @staff)
    travel 1.hour
    refunded_for_enquiry(3000)
    assert_equal [ had - 3000, 0 ], [ coach_has, refunded ]
  end

  test "a refund recorded before HiCoach kept when: it counts from the last time one was recorded" do
    had = shorter_lesson
    refunded_for_enquiry(3000, asked: 16_000).update_columns(recorded_refunds: [])
    travel 1.hour
    refunded_for_enquiry(2000, asked: 16_000)
    dispute = CardDispute.sole
    assert_equal [ 3000, 2000 ], dispute.refunds_recorded.map(&:last)
    assert_operator dispute.refunds_recorded.first.first, :<, dispute.refund_recorded_at
    assert_equal [ had, 5000 ], [ coach_has, refunded ]
  end

  # The S$30 is a refund of HiCoach's own that failed, which the recorded one stands in for: it was never the coach's.
  { 3000 => 4720, 5000 => 2720 }.each do |cents, left|
    test "a class: a refund of #{cents} cents for the enquiry stands in for the S$30 that didn't go through first" do
      class_with_30_held(asked: cents)
      dispute = refunded_for_enquiry(cents)
      assert_equal left, coach_has
      assert_includes note(dispute), held_words("S$30")
      assert_equal "HiCoach refunded #{Copy.money(cents)} of this payment for the bank's enquiry, and S$30 of that is from this refund, so the S$30 isn't sent any more.",
                   why_not(CardRefund.sole)
    end
  end

  test "a class: S$10 refunded for the enquiry leaves S$20 of the S$30 for staff to settle, and a second enquiry the rest" do
    class_with_30_held(asked: 1000)
    first = refunded_for_enquiry(1000)
    assert_includes note(first), held_words("S$10")
    assert_equal "HiCoach refunded S$10 of this payment for the bank's enquiry, and S$10 of that is from this refund. S$20 of the S$30 is still Sarah's, so settle that by hand.",
                 why_not(CardRefund.sole)
    travel 1.hour
    second = refunded_for_enquiry(4000, id: "dst_2")
    assert_equal 2720, coach_has
    assert_includes note(first), held_words("S$10")
    assert_includes note(second), held_words("S$20")
    assert_match(/, and S\$30 of that is from this refund, so the S\$30 isn't sent any more\.\z/, why_not(CardRefund.sole))
  end

  # Staff also gave back S$12.50 of what the class cost, off the coach, and that refund failed too. What is recorded is first for that one.
  # What is refunded for the enquiry => what of it is each refund's, and what the coach has.
  { 500 => [ 500, 0, 3470 ], 2000 => [ 1250, 750, 3470 ], 5000 => [ 1250, 3000, 2720 ] }.each do |cents, (of_gave, of_held, left)|
    test "a class: staff gave back S$12.50 too and it failed: #{cents} cents for the enquiry cover #{of_gave} of that and #{of_held} of the S$30" do
      class_with_30_held(asked: cents)
      kept = CardRefund.sole
      gave = staff_gave_back
      dispute = refunded_for_enquiry(cents)
      assert_equal left, coach_has
      of_held.positive? ? assert_includes(note(dispute), held_words(Copy.money(of_held))) : assert_no_match(/still held/, note(dispute))
      { gave => of_gave, kept => of_held }.each do |refund, covered|
        said = why_not(refund)
        next assert_match(/Check in Airwallex's web app that Sarah got it, or refund it there/, said) if covered.zero?

        assert_includes said, "#{Copy.money(covered)} of that is from this refund"
        assert_equal covered == refund.amount_cents, said.end_with?("isn't sent any more.")
      end
    end
  end

  # What is recorded first stands in for the S$12.50 that is off the coach already, then for the S$30 HiCoach holds. Staff settle
  # the S$12.50 only after that, and record S$5 more for the same enquiry: it doesn't count as settled before the first.
  # What is recorded first => what the coach has after the S$5, and what HiCoach still holds of the S$30.
  { 2000 => [ 3470, 1750 ], 3000 => [ 3470, 750 ] }.each do |first, (left, held)|
    test "a class: #{first} cents recorded, then the S$12.50 settled, then S$5 more recorded: the S$12.50 still counts first" do
      class_with_30_held(asked: 8000)
      gave = staff_gave_back
      refunded_for_enquiry(first, asked: 8000)
      assert_equal 3470, coach_has
      travel 1.hour
      Payments::SendRefund.by_hand!(gave, note: "In the refund for the bank.", hicoach_paid_cents: 1250, by: @staff, now: Time.current)
      travel 1.hour
      refunded_for_enquiry(500, asked: 8000)
      assert_equal [ left, held ], [ coach_has, Payments::Chargeback.left_of_held(payment) ]
      assert_includes why_not(CardRefund.find_by!(amount_cents: 3000)), "#{Copy.money(held)} of the S$30 is still Sarah's, so settle that by hand."
    end
  end

  def settle(refund, paid) = Payments::SendRefund.by_hand!(refund, note: "Paid the rest by PayNow.", hicoach_paid_cents: paid, by: @staff, now: Time.current)

  # S$5 is recorded for the enquiry, which leaves S$7.50 of what staff gave back. Staff pay Sarah that and settle it, so all
  # that is recorded later is for the S$30, and only what is more than those comes off the coach.
  # What is recorded later => what is still Sarah's of the S$30, and what the coach has.
  { 1000 => [ 2000, 3470 ], 2000 => [ 1000, 3470 ], 3000 => [ 0, 3470 ], 3750 => [ 0, 2720 ] }.each do |later, (still, left)|
    test "a class: S$7.50 of the S$12.50 paid by hand, then #{later} cents more recorded: #{still} cents are still Sarah's" do
      class_with_30_held(asked: 8000)
      kept = CardRefund.sole
      gave = staff_gave_back
      refunded_for_enquiry(500, asked: 8000)
      assert_includes why_not(gave), "S$7.50 of the S$12.50 is still Sarah's, so settle that by hand."
      assert_equal 750, Payments::Chargeback.still_theirs_cents(gave)
      travel 1.hour
      settle(gave, 750)
      assert_equal [ 3470, 3000 ], [ coach_has, Payments::Chargeback.left_of_held(payment) ]
      travel 1.hour
      dispute = refunded_for_enquiry(later, asked: 8000)
      assert_equal [ left, still ], [ coach_has, Payments::Chargeback.left_of_held(payment) ]
      assert_includes note(dispute), held_words(Copy.money(3000 - still))
      assert_includes why_not(kept), still.zero? ? "so the S$30 isn't sent any more." : "#{Copy.money(still)} of the S$30 is still Sarah's, so settle that by hand."
      assert_equal [ 500, 3000 - still ], [ gave, kept ].map { Payments::Chargeback.enquiry_paid_cents(CardRefund.find(_1.id)) }
    end
  end

  # What Sarah reads of the payment on the lesson's or class's page, and of its refunds under Payments; then what both read of the decision.
  def said
    about = payment.subject.class.find(payment.subject.id)
    back = Student::PaymentHistory.new(sarah).months.flat_map(&:rows).select { _1.title.start_with?("Refund: ") }.map { [ _1.lines.last, _1.cents ] }
    box = ->(side, viewer) { Disagreements::Page.for(about, side: side, viewer: viewer, now: Time.current).box.fetch(:line).delete_prefix("HiCoach looked into it. ") }
    [ Student::PaymentLine.new(about, sarah).call, back.sort_by { |line, cents| [ cents, line ] }, box.("student", sarah), box.("coach", daniel.user) ]
  end

  test "a class: what the enquiry's refund paid of a refund settled by hand is said once, to the student and the coach" do
    class_with_30_held(asked: 8000)
    travel 1.minute
    gave = staff_gave_back
    refunded_for_enquiry(500, asked: 8000)
    travel 1.hour
    settle(gave, 750)
    theirs = "S$12.50 didn't all go back to %s card: S$7.50 was settled another way."
    assert_equal [ "S$80 charged to your card, S$5 went back, S$30 couldn't be sent back, S$7.50 was settled another way",
                   [ [ "Sent back", -500 ], [ "S$30 couldn't be sent back", 0 ], [ "S$7.50 was settled another way", 0 ] ],
                   theirs % "your", theirs % "Sarah's" ], said
    travel 1.hour
    refunded_for_enquiry(3000, asked: 8000)
    assert_equal [ "S$80 charged to your card, S$35 went back, S$7.50 was settled another way",
                   [ [ "Sent back", -3500 ], [ "S$7.50 was settled another way", 0 ] ], theirs % "your", theirs % "Sarah's" ], said
  end

  test "a class: staff who paid all of it by hand, though the enquiry's refund paid a part, are read as they wrote it" do
    class_with_30_held(asked: 8000)
    travel 1.minute
    gave = staff_gave_back
    refunded_for_enquiry(500, asked: 8000)
    travel 1.hour
    settle(gave, 1250)
    assert_equal [ "S$80 charged to your card, S$5 went back, S$30 couldn't be sent back, S$12.50 was settled another way",
                   [ [ "Sent back", -500 ], [ "S$12.50 was settled another way", 0 ], [ "S$30 couldn't be sent back", 0 ] ],
                   "S$12.50 was settled another way.", "S$12.50 was settled another way." ], said
    # The oldest is said first, in whatever order the database hands them over.
    gave.update_columns(created_at: 1.day.ago)
    assert_equal "S$80 charged to your card, S$5 went back, S$12.50 was settled another way, S$30 couldn't be sent back", said.first
  end

  test "a class: a refund settled because the enquiry's refund paid all of it went back, and isn't said a second time" do
    class_with_30_held(asked: 8000)
    gave = staff_gave_back
    refunded_for_enquiry(1250, asked: 8000)
    travel 1.hour
    settle(gave, 0)
    assert_equal [ "S$80 charged to your card, S$12.50 went back, S$30 couldn't be sent back",
                   [ [ "Sent back", -1250 ], [ "S$30 couldn't be sent back", 0 ] ],
                   "S$12.50 went back to your card. The bank can take some days to show it.", "S$12.50 went back to Sarah's card and came off your wallet." ], said
  end

  test "a lesson: of S$80 given back, S$20 went back for the enquiry and staff paid the rest by hand" do
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
    travel_to t("2026-12-17 09:00")
    CardHoldsJob.perform_now
    travel_to t("2026-12-17 11:02")
    CardChargesJob.perform_now
    @intent = lesson.card_payments.sole.intent_id
    bank_says("RFI", "ACCEPTED", 8000)
    Disagreements::Write.new(lesson, user: sarah, side: "student", text: "Nobody came.", now: Time.current).call
    choice = Disagreements::Decide.choices(lesson.reload.disagreement, now: Time.current).find { |label, _| label.include?("all of it") }.last
    Disagreements::Decide.new(lesson.disagreement, choice: choice, decision: "All of it.", by: @staff, now: Time.current).call
    CardRefundsJob.perform_now
    travel 1.hour
    refunded_for_enquiry(2000, asked: 8000)
    travel 1.hour
    settle(CardRefund.sole, 6000)
    theirs = "S$80 didn't all go back to %s card: S$60 was settled another way."
    assert_equal [ "S$80 charged to your card, S$20 went back, S$60 was settled another way",
                   [ [ "Sent back", -2000 ], [ "S$60 was settled another way", 0 ] ], theirs % "your", theirs % "Sarah's" ], said
  end

  test "staff can't write less than what the enquiry's refund left, nor anything less before one is recorded" do
    class_with_30_held(asked: 8000)
    gave = staff_gave_back
    bank_says("RFI", "ACCEPTED", 8000)
    travel 1.hour
    assert_match(/its money can't cover any of this/, assert_raises(Admin::Refused) { settle(gave, 750) }.message)
    refunded_for_enquiry(500, asked: 8000)
    [ 0, 749 ].each do |paid|
      assert_equal "HiCoach's refund for the bank's enquiry covers only S$5 of this, so S$7.50 was still to pay. Nothing was marked.",
                   assert_raises(Admin::Refused) { settle(gave, paid) }.message
    end
    assert_nil gave.reload.settled_at
    refunded_for_enquiry(2000, asked: 8000)
    settle(gave, 0)
    assert_equal [ 0, 0 ], [ gave.reload.hicoach_paid_cents, Payments::Chargeback.bank_paid_cents(gave) ]
  end

  # The bank then takes all of it, and gives it back: it never paid the S$5, so staff aren't told to pay Sarah that again.
  test "what the enquiry's refund covered isn't called the bank's money when the bank takes the payment and gives it back" do
    class_with_30_held(asked: 8000)
    gave = staff_gave_back
    refunded_for_enquiry(500, asked: 8000)
    travel 1.hour
    settle(gave, 750)
    travel 1.hour
    taken = bank_says("CHARGEBACK", "REQUIRES_RESPONSE", 8000, id: "dst_2") && CardDispute.find_by!(airwallex_id: "dst_2")
    assert_includes note(taken), "S$7.50 was already settled by hand, and HiCoach paid it"
    assert_no_match(/because the bank's money covers it/, note(taken))
    bank_says("CHARGEBACK", "WON", 8000, id: "dst_2")
    assert_no_match(/the bank gave that back: pay Sarah/, note(taken).to_s)
    assert_equal [ 3470, 750 ], [ coach_has, gave.reload.hicoach_paid_cents ]
    assert gave.settled_by_hand?
  end

  # With M178: money the bank takes after HiCoach refunded it for the enquiry is the same money and counts once, whichever
  # number Airwallex gives it.
  %w[dst_1 dst_2].each do |id|
    number = id == "dst_1" ? "the same number" : "a new number"

    test "a lesson: S$30 refunded for the enquiry and then taken by the bank, #{number}: it is from what HiCoach holds, once" do
      had = shorter_lesson
      refunded_for_enquiry(3000)
      travel 1.hour
      bank_says("CHARGEBACK", "LOST", 3000, id: id)
      assert_equal [ had, 3000, 0 ], [ coach_has, refunded, bank_took ]
    end

    test "a lesson: S$30 refunded for an enquiry about S$100 and then S$70 taken, #{number}: S$80 from what HiCoach holds, S$20 off the coach until it is won" do
      had = shorter_lesson
      refunded_for_enquiry(3000, asked: 10_000)
      travel 1.hour
      dispute = bank_says("CHARGEBACK", "REQUIRES_RESPONSE", 7000, id: id)
      assert_equal [ had - 2000, 3000, 5000 ], [ coach_has, refunded, bank_took ]
      assert_includes note(dispute), held_words(id == "dst_1" ? "S$80" : "S$50")
      assert_no_match(/HiCoach bears/, note(dispute))
      bank_says("CHARGEBACK", "WON", 7000, id: id)
      assert_equal [ had, 3000, 0 ], [ coach_has, refunded, bank_took ]
    end

    test "a class: S$30 refunded for the enquiry and then taken by the bank, #{number}: the coach keeps S$47.20" do
      class_with_30_held(asked: 3000)
      refunded_for_enquiry(3000)
      travel 1.hour
      bank_says("CHARGEBACK", "LOST", 3000, id: id)
      assert_equal 4720, coach_has
    end

    test "a class: S$30 refunded for an enquiry about S$80 and then the other S$50 taken, #{number}: S$50 comes off the coach, and back when it is won" do
      class_with_30_held(asked: 8000)
      refunded_for_enquiry(3000, asked: 8000)
      travel 1.hour
      dispute = bank_says("CHARGEBACK", "REQUIRES_RESPONSE", 5000, id: id)
      assert_equal(-280, coach_has)
      # Only the S$30 that was refunded is from what HiCoach held, and it is said beside the enquiry.
      id == "dst_1" ? assert_includes(note(dispute), held_words("S$30")) : assert_no_match(/HiCoach still held/, note(dispute))
      assert_includes note(CardDispute.find_by!(airwallex_id: "dst_1")), held_words("S$30")
      bank_says("CHARGEBACK", "WON", 5000, id: id)
      assert_equal 4720, coach_has
    end
  end

  test "a lesson: the bank has S$30 and then asks about another S$70, which is refunded: S$80 from what HiCoach holds, S$20 off the coach until it is won" do
    had = shorter_lesson
    bank_says("CHARGEBACK", "REQUIRES_RESPONSE", 3000, id: "dst_0")
    assert_equal had, coach_has
    travel 1.hour
    refunded_for_enquiry(7000)
    assert_equal [ had - 2000, 5000, 3000 ], [ coach_has, refunded, bank_took ]
    bank_says("CHARGEBACK", "WON", 3000, id: "dst_0")
    assert_equal [ had, 7000, 0 ], [ coach_has, refunded, bank_took ]
  end
end
