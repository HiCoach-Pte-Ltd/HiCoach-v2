require "test_helper"

# M148 beside an enquiry HiCoach accepted: what HiCoach still holds of a payment pays first when the bank takes money, and only
# then. A refund HiCoach makes for an enquiry comes off the coach, as it did before M148.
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

  def bank_took = LeftOverPayment.find(payment.left_over_payment.id).bank_took_cents

  # What is refunded for the enquiry => what comes off the coach, with S$80 still with HiCoach.
  { 3000 => 3000, 8000 => 8000, 10_000 => 8000 }.each do |cents, off|
    test "a lesson made shorter: a refund of #{cents} cents for the enquiry takes #{off} off the coach, and nothing from the S$80 HiCoach holds" do
      had = shorter_lesson
      dispute = refunded_for_enquiry(cents)
      assert_equal [ had - off, off, 0 ], [ coach_has, dispute.taken_cents, bank_took ]
      assert_no_match(/HiCoach still held/, note(dispute))
    end
  end

  test "two enquiries, S$30 and S$70: S$80 comes off the coach, and never more" do
    had = shorter_lesson
    refunded_for_enquiry(3000)
    travel 1.hour
    refunded_for_enquiry(7000, id: "dst_2")
    assert_equal [ had - 8000, 0 ], [ coach_has, bank_took ]
  end

  # The S$30 is a refund of HiCoach's own that failed, which the recorded one stands in for: it was never the coach's.
  { 3000 => 4720, 5000 => 2720 }.each do |cents, left|
    test "a class: a refund of #{cents} cents for the enquiry stands in for the S$30 that didn't go through first" do
      class_with_30_held(asked: cents)
      refunded_for_enquiry(cents)
      assert_equal left, coach_has
    end
  end

  # With M178: money the bank takes after HiCoach refunded it for the enquiry is the same money and counts once, whichever
  # number Airwallex gives it.
  %w[dst_1 dst_2].each do |id|
    number = id == "dst_1" ? "the same number" : "a new number"

    test "a lesson: S$30 refunded for the enquiry and then taken by the bank, #{number}: S$30 off the coach, once" do
      had = shorter_lesson
      refunded_for_enquiry(3000)
      travel 1.hour
      bank_says("CHARGEBACK", "LOST", 3000, id: id)
      assert_equal [ had - 3000, 0 ], [ coach_has, bank_took ]
    end

    test "a lesson: S$30 refunded for an enquiry about S$100 and then S$70 taken, #{number}: S$30 off the coach, and the S$70 from what HiCoach holds" do
      had = shorter_lesson
      refunded_for_enquiry(3000, asked: 10_000)
      travel 1.hour
      dispute = bank_says("CHARGEBACK", "REQUIRES_RESPONSE", 7000, id: id)
      assert_equal [ had - 3000, 7000 ], [ coach_has, bank_took ]
      assert_includes note(dispute), held_words("S$70")
      bank_says("CHARGEBACK", "WON", 7000, id: id)
      assert_equal [ had - 3000, 0 ], [ coach_has, bank_took ]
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
      assert_no_match(/HiCoach still held/, note(dispute))
      bank_says("CHARGEBACK", "WON", 5000, id: id)
      assert_equal 4720, coach_has
    end
  end

  test "a lesson: the bank has S$30 and then asks about another S$70, which is refunded: the S$30 is from what HiCoach holds, the S$70 off the coach" do
    had = shorter_lesson
    bank_says("CHARGEBACK", "REQUIRES_RESPONSE", 3000, id: "dst_0")
    assert_equal had, coach_has
    travel 1.hour
    refunded_for_enquiry(7000)
    assert_equal [ had - 7000, 3000 ], [ coach_has, bank_took ]
    bank_says("CHARGEBACK", "WON", 3000, id: "dst_0")
    assert_equal [ had - 7000, 0 ], [ coach_has, bank_took ]
  end
end
