require "test_helper"

# Daniel gave Sarah credit back for a lesson she had paid S$80 for, and then her bank takes the S$80 back (Joshua, M128):
# the credit she hasn't used is taken, and comes back if the dispute is won.
class PaymentsCreditGivenBackTest < ActiveSupport::TestCase
  setup do
    travel_to t("2026-12-05 10:00")
    @bank = Payments.gateway = Payments::Fake.new
    give_card(sarah)
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"))
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)

  def charge
    Payments::PlaceHold.new(@lesson, now: Time.current).call
    travel_to t("2026-12-08 11:02")
    @lesson.update!(status: "completed")
    @payment = Payments::Charge.new(@lesson, now: Time.current).call
  end

  def give(minutes) = Waivers::Set.new(daniel, @lesson, minutes: minutes, now: Time.current).call

  def bank(stage, status, at:, cents: 8000, payment: @payment)
    travel_to t(at)
    id = "dst_#{payment.intent_id}"
    @bank.dispute_becomes(id, intent_id: payment.intent_id, stage: stage, status: status, amount_cents: cents)
    Payments::Chargeback.new(id, now: Time.current).call
  end

  # A second S$80 for the same lesson, which paid for nothing.
  def paid_twice
    second = @lesson.card_payments.create!(payer: sarah, payment_card: @payment.payment_card, amount_cents: 8000, status: "released", intent_id: "int_twice")
    LeftOverPayment.record(second, 8000, "what was owed is paid already")
    second
  end

  def takes_it(at: "2026-12-12 09:00", **) = bank("CHARGEBACK", "REQUIRES_RESPONSE", at: at, **)
  def gives_it_back(at: "2026-12-20 09:00", **) = bank("CHARGEBACK", "WON", at: at, **)
  def left = Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: @lesson.sport_id, now: Time.current).minutes
  def told = Notification.where(user: sarah, kind: %w[package_payment_taken_back package_payment_given_back]).order(:created_at, :id).map { Push::Words.for(_1).then { |said| [ said.title, said.body ] } }
  def off_the_wallet = CoachEarning.where(lesson: @lesson, source: %w[chargeback chargeback_returned]).sum(:amount_cents)

  def details = Coach::LessonDetails.new(daniel, @lesson.reload, now: Time.current).call

  def book(at) = create_confirmed(learner: :sarah_koh, starts_at: t(at), ends_at: t(at) + 1.hour).tap { Credits::Settle.new(_1, now: Time.current).call }

  test "her bank takes back a second payment, which paid for nothing: the hour stays hers, as the first one paid for the lesson" do
    charge
    give(60)
    dispute = takes_it(payment: paid_twice)
    assert_equal [ 60, 0, 0 ], [ left, dispute.credit_minutes, off_the_wallet ]
    assert_empty told
  end

  { "the one that paid for the lesson first" => :to_a, "the one that paid for nothing first" => :reverse }.each do |order, way|
    test "her bank takes back both payments, #{order}: only the one that paid for the lesson moves the hour" do
      charge
      give(60)
      second = paid_twice
      [ @payment, second ].public_send(way).each { takes_it(payment: _1) }
      assert_equal [ 0, -8000, 1 ], [ left, off_the_wallet, told.size ]

      gives_it_back(payment: second)
      assert_equal [ 0, -8000, 1 ], [ left, off_the_wallet, told.size ]

      gives_it_back(at: "2026-12-21 09:00")
      assert_equal [ 60, 0, [ "Payment taken back", "Credit is back" ] ], [ left, off_the_wallet, told.map(&:first) ]
    end
  end

  test "the unused hour is taken once while the bank has the money, and is hers again when the dispute is won" do
    charge
    give(60)
    assert_equal 60, left
    dispute = takes_it
    2.times { takes_it }
    assert_equal [ 0, 60, -8000 ], [ left, dispute.credit_minutes, off_the_wallet ]
    assert_match "off the coach's wallet; 1 h of credit given back for the lesson taken from the student", Payments::Chargeback.note(dispute)

    2.times { gives_it_back }
    assert_equal [ 60, 0, 0 ], [ left, dispute.reload.credit_minutes, off_the_wallet ]
    assert_equal [
      [ "Payment taken back", "Your bank took back the S$80 you paid for the lesson on Tue 8 Dec, 10:00 am with Daniel. " \
                              "Your 1 h of unused credit given back for it can't be booked." ],
      [ "Credit is back", "Your bank gave back the S$80 you paid for the lesson on Tue 8 Dec, 10:00 am with Daniel. " \
                          "Your 1 h of credit given back for it can be booked again." ]
    ], told
  end

  # With #1320: HiCoach accepted the bank's enquiry and refunded all of it.
  test "HiCoach refunds the S$80 for the bank's enquiry: she hasn't the hour as well, also once the bank drops it" do
    charge
    give(60)
    bank("RFI", "ACCEPTED", at: "2026-12-12 09:00")
    assert_equal 60, left
    travel_to t("2026-12-12 10:00")
    made = @bank.refund_in_web_app(@payment.intent_id, 8000)
    staff = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse")
    StaffMember.create!(email: staff.email, user: staff, approves_payouts: true)
    travel_to t("2026-12-12 11:00")
    dispute = Payments::Chargeback.new("dst_#{@payment.intent_id}", now: Time.current).record_refund([ made ], by: staff)
    assert_equal [ 0, 60, -8000 ], [ left, dispute.credit_minutes, off_the_wallet ]
    said = [ [ "Payment refunded", "HiCoach refunded the S$80 you paid for the lesson on Tue 8 Dec, 10:00 am with Daniel. " \
                                   "Your 1 h of unused credit given back for it can't be booked." ] ]
    assert_equal said, told
    refused = assert_raises(Requests::Refused) { give(30) }
    assert_equal "HiCoach refunded Sarah's payment for this lesson, so you can't change the credit you gave back.", refused.message

    bank("RFI", "REVERSED", at: "2026-12-20 09:00")
    assert_equal [ 0, said ], [ left, told ]
  end

  test "lost for good: the hour doesn't come back" do
    charge
    give(60)
    takes_it
    bank("CHARGEBACK", "LOST", at: "2026-12-20 09:00")
    assert_equal [ 0, 1 ], [ left, told.size ]
  end

  test "with her account switched off the hour is taken all the same, and she isn't told" do
    charge
    give(60)
    sarah.update_columns(switched_off_at: Time.current)
    takes_it
    assert_equal [ 0, [] ], [ left, told ]
  end

  test "the bank only asking, or taking a part of the payment, takes no credit" do
    charge
    give(60)
    bank("RFI", "REQUIRES_RESPONSE", at: "2026-12-12 09:00")
    assert_equal 60, left
    takes_it(cents: 3000)
    assert_equal [ 60, [] ], [ left, told ]
  end

  test "credit a booked lesson holds stays with it, and is taken once that lesson is cancelled" do
    charge
    give(60)
    next_one = book("2026-12-14 10:00")
    assert_equal 60, next_one.reload.reserved_credit_minutes
    dispute = takes_it
    assert_equal [ 60, 0 ], [ next_one.reload.reserved_credit_minutes, dispute.credit_minutes ]
    Lessons::CancelByStudent.new(sarah, next_one, scope: "this_lesson", now: Time.current).call
    assert_equal [ 0, 60 ], [ left, dispute.reload.credit_minutes ]
    gives_it_back
    assert_equal 60, left
  end

  test "used credit stays used, and she owes nothing for it" do
    charge
    give(60)
    used = book("2026-12-10 10:00")
    travel_to t("2026-12-10 11:05")
    used.update!(status: "completed")
    dispute = takes_it
    assert_equal [ 0, 0, [] ], [ left, dispute.credit_minutes, told ]
    assert_empty UnpaidCharge.where(payer: sarah, paid_at: nil)
  end

  test "a lesson paid half with credit: only the half the card paid for is taken" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: @lesson.sport, source: "moved", minutes: 30, added_at: Time.current, expires_on: Date.new(2027, 6, 1))
    Credits::TopUp.call(@lesson)
    @lesson.reload
    charge
    assert_equal 4000, @payment.charged_cents
    give(60)
    takes_it(cents: 4000)
    assert_equal 30, left
  end

  test "credit given while the bank only asked, which Daniel isn't told of, is taken with the money" do
    charge
    bank("RFI", "REQUIRES_RESPONSE", at: "2026-12-10 09:00")
    travel_to t("2026-12-11 09:00")
    give(60)
    2.times { takes_it }
    assert_equal [ 0, -8000 ], [ left, off_the_wallet ]
    gives_it_back
    assert_equal [ 60, 0 ], [ left, off_the_wallet ]
  end

  test "while the bank has the money Daniel can't change what he gave, and the lesson doesn't offer it" do
    charge
    give(30)
    assert_includes details[:actions], "waive"
    takes_it
    [ 60, 15 ].each do |minutes|
      refused = assert_raises(Requests::Refused) { give(minutes) }
      assert_equal [ "not_waivable", "Sarah's bank took back the payment for this lesson. While the bank has it, you can't change the credit you gave back." ],
                   [ refused.code, refused.message ]
    end
    assert_nothing_raised { give(30) }
    assert_not_includes details[:actions], "waive"
    assert_nil details.dig(:refund, :waiver)
    takes_it(at: "2026-12-13 09:00")
    assert_equal [ 0, 30 ], [ left, CreditBatch.find_by!(lesson: @lesson).minutes ]

    gives_it_back
    assert_includes details[:actions], "waive"
    give(60)
    assert_equal 60, left
  end

  test "the notice of an hour given back still says so" do
    charge
    give(60)
    assert_equal "Credit given back", Push::Words.for(Notification.find_by!(user: sarah, kind: "lesson_credit_given")).title
  end

  test "credit given after the bank took the money stays hers" do
    charge
    takes_it
    travel_to t("2026-12-12 10:00")
    give(60)
    bank("CHARGEBACK", "CHALLENGED", at: "2026-12-13 09:00")
    assert_equal 60, left
  end

  test "her next booked lesson gets the hour as it comes back" do
    charge
    give(60)
    takes_it
    next_one = book("2026-12-28 10:00")
    assert_equal 0, next_one.reload.reserved_credit_minutes
    gives_it_back
    assert_equal 60, next_one.reload.reserved_credit_minutes
  end
end
