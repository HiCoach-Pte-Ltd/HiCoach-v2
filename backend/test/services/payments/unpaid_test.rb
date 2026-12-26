require "test_helper"
require "support/no_fee_below_zero"

# A lesson that went ahead but whose card payment didn't go through at its end (spec, "A lesson that
# is still unpaid", decided 9 Dec 2026): recorded, the payer told and blocked, and paid later.
class PaymentsUnpaidTest < ActiveSupport::TestCase
  include NoFeeBelowZero

  def ended_at = t("2026-12-15 11:02")
  def later = t("2026-12-18 09:00")
  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)

  # Sarah Koh's own one-hour lesson with Daniel at S$80, Tue 15 Dec 10:00 to 11:00.
  def lesson(**attributes)
    create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), **attributes)
  end

  # The lesson reaches its end with no hold and the card says no. Returns the UnpaidCharge.
  def end_unpaid(fake, lesson)
    payment = Payments::Charge.new(lesson, now: ended_at).call
    fake.decline_with = nil
    fake.needs_action = false
    lesson.update!(status: "completed")
    Payments::Unpaid.record(lesson, payment, now: ended_at)
  end

  def pay(at: later) = Payments::Unpaid.pay(sarah, now: at)

  test "a declined charge is recorded once and the payer is told" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      charge = end_unpaid(fake, ended)
      assert_equal [ sarah, 8000, "issuer_declined", nil ], [ charge.payer, charge.amount_cents, charge.reason, charge.paid_at ]
      assert_equal "your card was declined", charge.why

      note = Notification.where(user: sarah, kind: "lesson_unpaid").sole
      assert_equal ended, note.lesson
      assert_equal [ 8000, "Daniel Reyes" ], note.data.values_at("amount_cents", "coach_name")

      # Recording it again changes nothing.
      assert_equal charge, Payments::Unpaid.record(ended, ended.card_payments.sole, now: later)
      assert_equal 1, Notification.where(kind: "lesson_unpaid").count
    end
    assert UnpaidCharge.owing_by?(sarah)
    assert_not UnpaidCharge.owing_by?(users(:lisa))
    assert_not UnpaidCharge.owing_by?(nil)
  end

  test "paying takes the money, records the coach's earning then, and nothing is owed any more" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      end_unpaid(fake, ended)
      assert_nil daniel.coach_earnings.find_by(lesson: ended)

      paid = pay.sole
      assert_equal later, paid.paid_at
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal %w[failed charged], ended.card_payments.order(:created_at).map(&:status)
      earning = daniel.coach_earnings.find_by!(lesson: ended)
      assert_equal [ 7612, "lesson_charge", later ], [ earning.amount_cents, earning.source, earning.earned_at ]
      assert_not UnpaidCharge.owing_by?(sarah)

      # Nothing is left to pay, so nothing more is taken.
      assert_empty pay(at: later + 1.hour)
      assert_equal 1, fake.captured.size
    end
  end

  test "a card that is declined again stays owed, with no earning" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      end_unpaid(fake, ended)
      fake.decline_with = "risk_declined"

      assert_not pay.sole.paid?
      assert_equal %w[failed failed], ended.card_payments.order(:created_at).map(&:status)
      assert_nil daniel.coach_earnings.find_by(lesson: ended)
      assert UnpaidCharge.owing_by?(sarah)
    end
  end

  test "a bank that wants an approval at the next try too: nothing is taken, and it stays owed" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      end_unpaid(fake, ended)
      fake.needs_action = true

      assert_equal [ false, "needs_approval" ], pay.sole.then { [ _1.paid?, _1.reason ] }
      assert_empty fake.captured
      assert UnpaidCharge.owing_by?(sarah)
    end
  end

  test "a declined try heard of after another has taken the money: nothing is owed, and she isn't told to pay" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      declined = Payments::Charge.new(ended, now: ended_at).call
      fake.decline_with = nil
      Payments::Charge.new(ended, now: ended_at).call
      assert_equal [ 8000 ], fake.captured.map(&:last)

      assert_nil Payments::Unpaid.record(ended, declined, now: ended_at)
      assert_not UnpaidCharge.owing_by?(sarah)
      assert_empty Notification.where(user: sarah, kind: "lesson_unpaid")
    end
  end

  test "a bank that wanted an approval: that payment is let go and the next try starts afresh" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.needs_action = true
      charge = end_unpaid(fake, ended)
      assert_equal [ "needs_approval", "your bank wanted you to approve the payment" ], [ charge.reason, charge.why ]
      waiting = ended.card_payments.sole
      assert_equal "needs_action", waiting.status

      assert pay.sole.paid?
      assert_equal [ waiting.intent_id ], fake.released
      assert_equal %w[released charged], ended.card_payments.order(:created_at).map(&:status)
    end
  end

  test "when Airwallex can't be reached it stays owed, and is paid at the next try" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      end_unpaid(fake, ended)

      fake.down = true
      assert_raises(Payments::Unavailable) { pay }
      assert UnpaidCharge.owing_by?(sarah)

      fake.down = false
      assert pay(at: later + 5.minutes).sole.paid?
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal 1, daniel.coach_earnings.where(lesson: ended).count
    end
  end

  # Lisa, on the staff list and named to approve payouts.
  def approver
    staff = users(:lisa)
    StaffMember.create!(email: "lisa@hicoach.app", user: staff, approves_payouts: true) unless StaffMember.approves_payouts?(staff)
    staff
  end

  def earnings(lesson) = daniel.coach_earnings.where(lesson: lesson).pluck(:amount_cents, :source)

  # Sarah's card was declined at the lesson's end: S$80 owed. The card is saved before the lesson
  # is made, so the lesson's payer has it.
  def owed(fake, ended = nil)
    give_card(sarah) unless sarah.payment_cards.exists?
    fake.decline_with = "issuer_declined"
    end_unpaid(fake, ended || lesson)
  end

  test "covering: HiCoach pays the coach now, the payer still owes, and their later payment is HiCoach's" do
    with_payments do |fake|
      charge = owed(fake)
      ended = charge.lesson
      Payments::Unpaid.cover(charge, by: approver, now: later)

      assert_equal [ later, approver ], [ charge.reload.covered_at, charge.covered_by ]
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(ended)
      assert UnpaidCharge.owing_by?(sarah)
      error = assert_raises(Admin::Refused) { Payments::Unpaid.cover(charge, by: approver, now: later) }
      assert_equal "HiCoach has covered that lesson already.", error.message

      # Sarah pays by card later: the money is taken, and Daniel isn't paid a second time.
      assert pay(at: later + 1.day).sole.paid?
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(ended)
    end
  end

  # The money was taken and the coach earned, but what was owed was never marked paid: a row left so by a
  # server that stopped between the two, before the charge marked it itself.
  def taken_but_still_owing(fake, ended = nil)
    charge = owed(fake, ended)
    assert_equal "charged", Payments::Charge.new(charge.lesson, now: later).call.status
    charge.update_columns(paid_at: nil)
    charge
  end

  test "a lesson whose money has been taken can't be covered or marked paid as well, and stops reading as owing" do
    with_payments do |fake|
      charge = taken_but_still_owing(fake)
      error = assert_raises(Admin::Refused) { Payments::Unpaid.cover(charge, by: approver, now: later + 1.hour) }
      assert_equal "That lesson is paid already.", error.message
      assert_equal [ later + 1.hour, nil, nil ], [ charge.reload.paid_at, charge.covered_at, charge.paid_to ]
      assert_not UnpaidCharge.owing_by?(sarah)
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(charge.lesson)

      second = taken_but_still_owing(fake, create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 12:00"), ends_at: t("2026-12-15 13:00")))
      error = assert_raises(Admin::Refused) { Payments::Unpaid.mark_paid(second, to: "hicoach", by: approver, now: later + 1.hour) }
      assert_equal "That lesson is paid already.", error.message
      assert_equal [ later + 1.hour, nil, nil ], [ second.reload.paid_at, second.paid_to, second.marked_paid_by ]
      assert_not UnpaidCharge.owing_by?(sarah)
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(second.lesson)
      assert_equal [ 8000, 8000 ], fake.captured.map(&:last)
    end
  end

  # What Daniel was told of it, oldest first.
  def coach_told = Notification.where(user: daniel.user, kind: %w[lesson_not_paid_yet lesson_paid_later]).order(:created_at).map { [ _1.title, _1.body ] }
  def not_paid_yet = [ "Not paid for yet", "Sarah's payment for the lesson on Tue 15 Dec, 10:00 am didn't go through. Sarah can't book again until it's paid, and you're paid once the money arrives." ]
  def paid_now = [ "Paid for now", "Sarah has paid for the lesson on Tue 15 Dec, 10:00 am, so you're paid for it too." ]

  test "the coach reads that a lesson isn't paid, and once that it was paid later" do
    with_payments do |fake|
      owed(fake)
      assert_equal [ not_paid_yet ], coach_told
      fake.decline_with = "issuer_declined"
      pay
      assert_equal [ not_paid_yet ], coach_told, "declined again is no news"
      fake.decline_with = nil
      2.times { pay(at: later + 1.day) }
      assert_equal [ not_paid_yet, paid_now ], coach_told
    end
  end

  test "a coach whose account is switched off isn't told that a lesson was paid later" do
    with_payments do |fake|
      owed(fake)
      daniel.user.update_columns(switched_off_at: later)
      pay
      assert_equal [ not_paid_yet ], coach_told
    end
  end

  test "HiCoach covers the coach: they read that, and nothing more when the student pays" do
    with_payments do |fake|
      Payments::Unpaid.cover(owed(fake), by: approver, now: later)
      pay(at: later + 1.day)
      assert_equal [ not_paid_yet, [ "HiCoach has paid you", "Sarah hasn't paid for the lesson on Tue 15 Dec, 10:00 am yet. HiCoach has paid you for it." ] ], coach_told
    end
  end

  { "hicoach" => 1, "coach" => 0 }.each do |to, times|
    test "staff mark it paid to the #{to} outside the app: the coach hears that they are paid for it #{times} times" do
      with_payments { |fake| Payments::Unpaid.mark_paid(owed(fake), to: to, by: approver, now: later) }
      assert_equal [ not_paid_yet, *([ paid_now ] * times) ], coach_told
    end
  end

  test "a notice for the coach that fails doesn't undo the payment" do
    with_payments do |fake|
      charge = owed(fake)
      Notify.stub(:record, ->(**) { raise "no notices today" }) { pay }
      assert charge.reload.paid?
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(charge.lesson)
    end
  end

  test "a notice for the coach that fails: what is owed is recorded all the same, and the payer is told" do
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      record = Notify.method(:record)
      ended = lesson
      Notify.stub(:record, ->(**given) { given[:kind] == "lesson_not_paid_yet" ? Notification.connection.execute("SELECT no_such_column") : record.call(**given) }) do
        ended.transaction { end_unpaid(fake, ended) }
      end
      assert_equal [ "completed", 8000 ], [ ended.reload.status, ended.unpaid_charge.amount_cents ]
      assert_equal %w[lesson_unpaid], Notification.where(lesson: ended).pluck(:kind)
    end
  end

  test "for a place in a class the refusals say class, not lesson" do
    lisa = users(:lisa)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-10T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: t("2026-12-08 08:45")).call
    place = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    charge = UnpaidCharge.create!(group_class_place: place, payer: lisa, amount_cents: 6000, reason: "issuer_declined")
    refused = ->(&act) { assert_raises(Admin::Refused, &act).message }

    Payments::Unpaid.cover(charge, by: approver, now: later)
    assert_empty coach_told, "Daniel never read that it wasn't paid"
    assert_equal "HiCoach has covered that class already.", refused.call { Payments::Unpaid.cover(charge, by: approver, now: later) }
    assert_match "HiCoach has paid the coach for this class already",
                 refused.call { Payments::Unpaid.mark_paid(charge, to: "coach", by: approver, now: later) }
    Payments::Unpaid.mark_paid(charge, to: "hicoach", by: approver, now: later)
    assert_equal [ [ "S$60 is marked as paid", "HiCoach marked the S$60 for Chloe's class on Thu 10 Dec, 8:00 am as paid to HiCoach. You can book again.",
                     "/my/classes/#{group_class.id}" ] ], told_paid(lisa)
    assert_equal "That class is paid already.", refused.call { Payments::Unpaid.mark_paid(charge, to: "hicoach", by: approver, now: later) }
    assert_equal "That class is paid already.", refused.call { Payments::Unpaid.cover(charge, by: approver, now: later) }
  end

  test "paid to HiCoach outside the app: the coach earns as usual and the payer can book again" do
    with_payments do |fake|
      charge = owed(fake)
      Payments::Unpaid.mark_paid(charge, to: "hicoach", by: approver, now: later)

      assert_equal [ later, "hicoach", approver ], [ charge.reload.paid_at, charge.paid_to, charge.marked_paid_by ]
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(charge.lesson)
      assert_not UnpaidCharge.owing_by?(sarah)
      assert_empty fake.captured
      error = assert_raises(Admin::Refused) { Payments::Unpaid.mark_paid(charge, to: "coach", by: approver, now: later) }
      assert_equal "That lesson is paid already.", error.message
    end
  end

  test "paid to the coach in person: no earning; after HiCoach covered the coach it is refused" do
    with_payments do |fake|
      charge = owed(fake)
      Payments::Unpaid.mark_paid(charge, to: "coach", by: approver, now: later)
      assert_equal "coach", charge.reload.paid_to
      assert_empty earnings(charge.lesson)
      assert_not UnpaidCharge.owing_by?(sarah)

      covered = owed(fake, create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 12:00"), ends_at: t("2026-12-15 13:00")))
      Payments::Unpaid.cover(covered, by: approver, now: later)
      error = assert_raises(Admin::Refused) { Payments::Unpaid.mark_paid(covered, to: "coach", by: approver, now: later) }
      assert_match "ask the coach to pass it on", error.message
      assert_not covered.reload.paid?

      # Paid to HiCoach instead: Daniel was paid already, so nothing more is earned.
      Payments::Unpaid.mark_paid(covered, to: "hicoach", by: approver, now: later)
      assert covered.reload.paid?
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(covered.lesson)
    end
  end

  # What the payer was told when staff marked it paid: the title, the words and the page it opens.
  def told_paid(user = sarah)
    Notification.where(user: user, kind: "owed_marked_paid").order(:created_at).map { Push::Words.for(_1).then { |message| [ message.title, message.body, message.address ] } }
  end

  test "marked as paid by staff, the payer is told, and that they can book again only once nothing is owed" do
    with_payments do |fake|
      first = owed(fake)
      second = owed(fake, create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 12:00"), ends_at: t("2026-12-15 13:00")))
      Payments::Unpaid.cover(first, by: approver, now: later)
      assert_empty told_paid, "she still owes it"

      Payments::Unpaid.mark_paid(first, to: "hicoach", by: approver, now: later)
      assert_equal [ [ "S$80 is marked as paid", "HiCoach marked the S$80 for your lesson on Tue 15 Dec, 10:00 am as paid to HiCoach. " \
                                                 "You still have S$80 to pay before you can book again.", "https://hicoach.app/account/card" ] ], told_paid

      Payments::Unpaid.mark_paid(second, to: "coach", by: approver, now: later)
      assert_equal [ "S$80 is marked as paid", "HiCoach marked the S$80 for your lesson on Tue 15 Dec, 12:00 pm as paid to Daniel. You can book again.",
                     "/my/lessons/#{second.lesson_id}" ], told_paid.last

      assert_raises(Admin::Refused) { Payments::Unpaid.mark_paid(second, to: "coach", by: approver, now: later) }
      assert_equal 2, told_paid.size
    end
  end

  test "nobody whose account is switched off is told that it is marked paid" do
    with_payments do |fake|
      charge = owed(fake)
      sarah.update_columns(switched_off_at: later)
      Payments::Unpaid.mark_paid(charge, to: "hicoach", by: approver, now: later)
      assert_predicate charge.reload, :paid?
      assert_empty told_paid
    end
  end

  test "marking it paid lets go of a bank approval still waiting, so the card isn't charged as well" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.needs_action = true
      charge = end_unpaid(fake, ended)
      waiting = ended.card_payments.sole

      Payments::Unpaid.mark_paid(charge, to: "hicoach", by: approver, now: later)
      assert_equal [ waiting.intent_id ], fake.released
      assert_equal "released", waiting.reload.status
    end
  end

  test "only staff named to approve payouts can cover a coach or mark a lesson paid" do
    with_payments do |fake|
      charge = owed(fake)
      staff = users(:lisa)
      StaffMember.create!(email: "lisa@hicoach.app", user: staff)
      [ -> { Payments::Unpaid.cover(charge, by: staff, now: later) },
        -> { Payments::Unpaid.mark_paid(charge, to: "hicoach", by: staff, now: later) } ].each do |act|
        assert_equal Payments::Unpaid::APPROVERS_ONLY, assert_raises(Admin::Refused, &act).message
      end
      assert_not charge.reload.covered?
      assert_not charge.paid?
      assert_empty earnings(charge.lesson)
    end
  end

  test "a lesson paid wholly with credits owes nothing" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      payment = Payments::Charge.new(ended, now: ended_at).call
      ended.update!(reserved_credit_minutes: 60)
      assert_nil Payments::Unpaid.record(ended, payment, now: ended_at)
      assert_equal 0, UnpaidCharge.count
    end
  end

  # Sarah pays for the unpaid lesson on Airwallex's screen, which takes the money where it should have held
  # it, and the app is closed before it tells HiCoach: only Airwallex's own message arrives (Payments::Sync).
  # Returns the payment, as HiCoach still has it: waiting for the bank.
  def taken_by_the_screen(fake, charge)
    intent = Payments::Approval.new(charge.lesson, sarah, now: later).start.fetch(:intent_id)
    fake.approve(intent)
    fake.intent_becomes(intent, "SUCCEEDED")
    charge.lesson.card_payments.find_by!(intent_id: intent)
  end

  test "money Airwallex's screen took for an unpaid lesson, heard of only from Airwallex: it is paid, and HiCoach can't cover it too" do
    with_payments do |fake|
      charge = owed(fake)
      payment = taken_by_the_screen(fake, charge)
      Payments::Sync.new(payment, now: later).call

      assert_equal [ "charged", 8000 ], [ payment.reload.status, payment.charged_cents ]
      assert_equal later, charge.reload.paid_at
      assert_not UnpaidCharge.owing_by?(sarah)
      error = assert_raises(Admin::Refused) { Payments::Unpaid.cover(charge, by: approver, now: later) }
      assert_equal "That lesson is paid already.", error.message
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(charge.lesson)

      # Airwallex's message a second time, and Pay now after it, change nothing; HiCoach took nothing itself.
      Payments::Sync.new(payment, now: later + 1.hour).call
      assert_empty pay(at: later + 1.day)
      assert_equal later, charge.reload.paid_at
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(charge.lesson)
      assert_empty fake.captured
    end
  end

  test "money Airwallex's screen took for a lesson HiCoach had covered: it is paid, and the coach isn't paid again" do
    with_payments do |fake|
      charge = owed(fake)
      Payments::Unpaid.cover(charge, by: approver, now: later)
      Payments::Sync.new(taken_by_the_screen(fake, charge), now: later).call

      assert charge.reload.paid?
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(charge.lesson)
    end
  end

  test "an amount Airwallex took that isn't the one HiCoach asked for is recorded as nothing, and staff are told" do
    with_payments do |fake|
      charge = owed(fake)
      payment = taken_by_the_screen(fake, charge)
      logged = []
      fake.stub(:intent, fake.intent(payment.intent_id).with(amount_cents: 5000)) do
        Rails.logger.stub(:error, ->(line) { logged << line }) { Payments::Sync.new(payment, now: later).call }
      end

      assert_equal [ "needs_action", nil ], [ payment.reload.status, payment.charged_cents ]
      assert_not charge.reload.paid?
      assert_empty earnings(charge.lesson)
      assert_equal 1, logged.grep(/took 5000 cents.*HiCoach asked for 8000 cents/).size
    end
  end

  # Cards from abroad are refused before their money is taken. Once it is taken it is kept: sending it back can cost a fee
  # (Joshua, 23 Dec 2026).
  test "money Airwallex's screen took for an unpaid lesson on a card from abroad is kept, and the lesson is paid" do
    with_payments do |fake|
      charge = owed(fake)
      intent = Payments::Approval.new(charge.lesson, sarah, now: later).start.fetch(:intent_id)
      fake.approve(intent, issuer_country: "MY")
      fake.intent_becomes(intent, "SUCCEEDED")
      Payments::Sync.new(charge.lesson.card_payments.find_by!(intent_id: intent), now: later).call
      assert charge.reload.paid?
      assert_equal [ [ 7612, "lesson_charge" ] ], earnings(charge.lesson)
    end
  end

  test "money Airwallex's screen took for a lesson paid meanwhile isn't recorded, and the log says why" do
    with_payments do |fake|
      logged = []
      sync = ->(payment) { Rails.logger.stub(:error, ->(line) { logged << line }) { Payments::Sync.new(payment, now: later).call } }

      # HiCoach decided a disagreement for the student while the screen was open: nothing is owed any more.
      charge = owed(fake)
      payment = taken_by_the_screen(fake, charge)
      charge.update!(paid_at: later, paid_to: UnpaidCharge::NOBODY)
      sync.call(payment)
      assert_equal 1, logged.grep(/took 8000 cents.*what was owed is paid already/).size

      assert_equal %w[needs_action], charge.lesson.card_payments.where(intent_id: payment.intent_id).pluck(:status)
      assert_empty earnings(charge.lesson)
    end
  end

  # The bank's screen asks for the lesson's price when it was opened, and the jobs stood still or it would have been asked for
  # again. By the end less is owed than the bank takes then. Returns the lesson and its payment, once owed is owed for it.
  def owed_less(fake, owed, **booked)
    give_card(sarah)
    fake.needs_action = true
    ended = lesson(**booked)
    payment = Payments::PlaceHold.new(ended, now: t("2026-12-14 09:30")).call
    yield ended if block_given?
    travel_to(ended_at + 5.minutes) { CardChargesJob.perform_now }
    assert_equal owed, ended.reload.unpaid_charge.amount_cents
    fake.intent_becomes(payment.intent_id, "SUCCEEDED")
    [ ended, payment ]
  end

  def hear(payment) = 2.times { Payments::Sync.new(payment.reload, now: later).call }

  # What was taken, what the coach has, and what staff read is over: once each, and nothing went back by itself.
  def assert_paid_with_rest(ended, payment, taken:, owed:, source: "lesson_charge")
    assert_equal [ "charged", taken ], [ payment.reload.status, payment.charged_cents ]
    assert ended.unpaid_charge.reload.paid?
    assert_equal [ [ ended.fee.coach_receives_cents(owed), source ] ], earnings(ended)
    assert_equal [ [ payment.id, taken - owed, LeftOverPayment::OWED_LESS ] ], LeftOverPayment.pluck(:card_payment_id, :amount_cents, :why)
    assert_equal "#{Copy.money(taken)} charged to your card, HiCoach is asked to settle the other #{Copy.money(taken - owed)}",
                 Student::PaymentLine.new(Lesson.find(ended.id), sarah).call
    assert_includes Coach::LessonDetails.new(daniel, Lesson.find(ended.id), now: later).call[:payment].to_s, "HiCoach settles the other #{Copy.money(taken - owed)} with Sarah."
    assert_equal 0, CardRefund.count
    assert_not UnpaidCharge.owing_by?(sarah)
  end

  two_hours = { ends_at: Time.find_zone!("Asia/Singapore").parse("2026-12-15 12:00") }
  shorter = ->(ended) { ended.update!(ends_at: ended.starts_at + 1.hour) }
  { "made shorter" => [ two_hours, shorter, 16_000, 8000 ],
    "made shorter, with a distance charge" => [ { **two_hours, surcharge_cents: 1500, surcharge_km: 12 }, shorter, 17_500, 9500 ],
    "moved to a place with no distance charge" => [ { surcharge_cents: 1500, surcharge_km: 12 }, ->(ended) { ended.update!(surcharge_cents: 0, surcharge_km: nil) }, 9500, 8000 ],
    "made shorter, with S$10 off by a code" => [ { **two_hours, code: 1000 }, shorter, 15_000, 7000 ] }.each do |how, (booked, change, taken, owed)|
    test "a lesson #{how} while the bank's screen was open, owed for when the money comes: it pays what is owed, and staff have the rest to settle" do
      with_payments do |fake|
        code = PromoCode.create!(coach_profile: daniel, code: "TENOFF", amount_off_cents: booked[:code]) if booked[:code]
        ended, payment = owed_less(fake, owed, **booked.except(:code), **{ promo_code: code }.compact, &change)
        hear(payment)
        assert_paid_with_rest(ended, payment, taken: taken, owed: owed)
      end
    end
  end

  test "cancelled late, so with no trip and no distance charge, while the bank's screen was open: the same" do
    with_payments do |fake|
      ended, payment = owed_less(fake, 8000, surcharge_cents: 1500, surcharge_km: 12) do |booked|
        travel_to(t("2026-12-15 08:00")) { Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: Time.current).call }
      end
      hear(payment)
      assert_paid_with_rest(ended, payment, taken: 9500, owed: 8000, source: "cancellation_charge")
    end
  end

  test "a package's credit pays half of what is owed while the bank's screen is open: the card's money pays the other half, and staff have the rest" do
    with_payments do |fake|
      ended, payment = owed_less(fake, 8000)
      package = Package.create!(coach_profile: daniel, sport: ended.sport, hours: 2, price_cents: 16_000, payout: "per_lesson")
      purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: ended.sport, payer: sarah, fee: ended.fee, hours: 2, price_cents: 16_000,
                                         charged_cents: 16_000, expiry_weeks: 52, payout: "per_lesson", status: "paid", paid_at: later)
      purchase.create_credit_batch!(payer: sarah, coach_profile: daniel, sport: ended.sport, source: "package", minutes: 30, added_at: later, expires_on: "2027-12-01")
      Packages::PayOwed.call(purchase, now: later)
      assert_equal 4000, ended.unpaid_charge.reload.amount_cents
      hear(payment)
      assert_equal [ [ payment.id, 4000, LeftOverPayment::OWED_LESS ] ], LeftOverPayment.pluck(:card_payment_id, :amount_cents, :why)
      assert_includes earnings(ended), [ ended.fee.coach_receives_cents(4000), "lesson_charge" ]
      assert_equal 2, earnings(ended).size
      assert ended.unpaid_charge.reload.paid?
    end
  end

  test "HiCoach had covered the coach for the shorter lesson: nobody is paid again, and staff still have the rest to settle" do
    with_payments do |fake|
      ended, payment = owed_less(fake, 8000, **two_hours, &shorter)
      Payments::Unpaid.cover(ended.unpaid_charge, by: approver, now: later)
      hear(payment)
      assert_paid_with_rest(ended, payment, taken: 16_000, owed: 8000)
    end
  end

  test "another card paid what is owed before the first one's money is heard of: all of that is staff's to settle" do
    with_payments do |fake|
      ended, payment = owed_less(fake, 8000, **two_hours, &shorter)
      paid = CardPayment.create!(lesson: ended, payer: sarah, payment_card: payment.payment_card, amount_cents: 8000, charged_cents: 8000, status: "charged",
                                 settled_at: later, intent_id: "int_other")
      Payments::Charge.earn(ended, 8000, now: later)
      ended.unpaid_charge.update!(paid_at: later)
      hear(payment)
      assert_equal [ [ payment.id, 16_000, "what was owed is paid already" ] ], LeftOverPayment.pluck(:card_payment_id, :amount_cents, :why)
      assert_equal [ paid ], ended.card_payments.where(status: "charged")
      assert_equal 1, earnings(ended).size
    end
  end

  test "the bank takes back what a shorter lesson was paid with: the coach gives back the lesson's part only" do
    with_payments do |fake|
      ended, payment = owed_less(fake, 8000, **two_hours, &shorter)
      hear(payment)
      fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 16_000)
      Payments::Chargeback.new("dst_1", now: later).call
      assert_equal [ [ -8000, "chargeback" ], [ 7612, "lesson_charge" ] ], earnings(ended).sort
    end
  end

  # Staff let the open payments go and then mark it paid. Sarah taps Pay now between the two, and her money
  # is held: the charge is about to take it, so marking it paid outside the app would pay Daniel twice.
  test "marked paid outside the app in the moment Pay now holds the money: refused, and the card pays it once" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      charge = end_unpaid(fake, ended)
      held = -> { Payments::PlaceHold.new(Lesson.find(ended.id), now: later).call }
      charge.define_singleton_method(:with_lock) { |*args, &block| held.call && super(*args, &block) }

      error = assert_raises(Admin::Refused) { Payments::Unpaid.mark_paid(charge, to: "hicoach", by: approver, now: later) }
      assert_equal "A card payment for that lesson is going through right now. Look again in a minute.", error.message
      assert_not charge.reload.paid?
      assert_empty earnings(ended)

      assert pay.sole.paid?
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal 1, earnings(ended).size
    end
  end

  # The bank's screen asks for S$80. The lesson is made 30 minutes longer, S$120, and ends before the bank's answer comes.
  # The jobs stood still, or it would have been let go and asked for again. The S$40 is owed (M166).
  def made_longer_at_the_bank(fake)
    give_card(sarah)
    fake.needs_action = true
    booked = lesson
    payment = Payments::PlaceHold.new(booked, now: t("2026-12-14 09:30")).call
    booked.update!(ends_at: t("2026-12-15 11:30"))
    fake.intent_becomes(payment.intent_id, "SUCCEEDED")
    [ booked, payment ]
  end

  def run_charges(at) = travel_to(t(at)) { CardChargesJob.perform_now }
  def hear_on_the_day(payment) = Payments::Sync.new(payment, now: t("2026-12-15 11:40")).call

  { "all of it was owed by then" => true, "nothing was owed yet" => false }.each do |order, owed_first|
    test "S$80 is taken for a lesson that now costs S$120, and #{order}: it pays its part, and S$40 is owed" do
      with_payments do |fake|
        booked, payment = made_longer_at_the_bank(fake)
        if owed_first
          fake.stub(:intent, fake.intent(payment.intent_id).with(status: "REQUIRES_CUSTOMER_ACTION")) { run_charges("2026-12-15 11:35") }
          assert_equal 12_000, booked.reload.unpaid_charge.amount_cents
        end
        assert_no_error_reported do
          2.times { hear_on_the_day(payment.reload) }
          2.times { |n| run_charges("2026-12-15 11:4#{5 + n}") }
        end

        owed = booked.reload.unpaid_charge
        assert_equal [ 4000, UnpaidCharge::MADE_LONGER, false ], [ owed.amount_cents, owed.reason, owed.paid? ]
        assert_equal [ [ "credited", 8000 ] ], booked.card_payments.pluck(:status, :charged_cents)
        assert_equal [ [ 7612, "package_credit_used" ] ], earnings(booked)
        assert UnpaidCharge.owing_by?(sarah)
        assert_empty fake.captured
      end
    end
  end

  test "all of the money was taken: staff are told nothing" do
    with_payments do |fake|
      payment = taken_by_the_screen(fake, owed(fake))
      assert_no_error_reported { Payments::Sync.new(payment, now: later).call }
      assert_equal "charged", payment.reload.status
    end
  end
end
