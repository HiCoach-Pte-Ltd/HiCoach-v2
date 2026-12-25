require "test_helper"

# Airwallex took the money for a place in a group class where it was only to hold it (M127): once the place has nothing
# to pay, it goes back to the card. The class is Wed 16 Dec, 8:00 am, S$60 each for two.
class PaymentsPlaceMoneyBackTest < ActiveSupport::TestCase
  setup do
    travel_to t("2026-12-12 08:45")
    @bank = Payments.gateway = Payments::Fake.new
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 3,
               min_students: 2, title: "Clinic", rates: [ 2, 3 ].map { { students: _1, hourly_rate_cents: 6000 } } }
    @class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    give_card(sarah)
    @place = @class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
  end
  teardown { Payments.gateway = nil }

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)

  # Her bank approves the payment and Airwallex's screen takes it. Airwallex's message says so. kept: the place keeps it to
  # be paid from (Payments::TakenEarly.keeps?). Without that it paid for nothing at once, as before M141.
  def taken(kept: true)
    intent = Payments::ClassApproval.new(@place, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.intent_becomes(intent, "SUCCEEDED")
    # The stand-in bank gives back only what it knows it took.
    @bank.captured << [ intent, 6000 ]
    hear = -> { Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call }
    kept ? hear.call : Payments::TakenEarly.stub(:keeps?, false) { hear.call }
  end

  def leave = GroupClasses::Leave.new(@class, sarah, learner_id: @place.learner_id, scope: "this_class", now: Time.current).then { _1.notice(_1.call) }

  # Below the page's own sentence, on hicoach.app and in the app.
  def said_on_page(user = sarah)
    line = GroupClasses::Page.new(GroupClass.find(@class.id), user, now: Time.current).money_back_line
    lines = Student::App::ClassScreen.new(GroupClass.find(@class.id), user, now: Time.current).call.fetch(:lines)
    assert_equal line ? 1 : 0, lines.join(" ").scan("already taken from your card").size
    line
  end

  def jobs
    ClassPaymentsJob.perform_now
    CardRefundsJob.perform_now
  end

  def sent_back = @bank.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }

  def assert_all_back(payment)
    3.times { jobs }
    assert_equal [ [ payment.intent_id, 6000 ] ], sent_back
    assert_equal [ "returned", 6000 ], payment.reload.values_at(:status, :charged_cents)
    assert_empty LeftOverPayment.open
    assert_empty CoachEarning.where(group_class_place: @place)
    assert_empty CreditBatch.where(payer: sarah)
  end

  # HiCoach records it as the place's payment only once the class is over, four days after Airwallex's line.
  test "she comes to the class: the morning comparison with Airwallex's list finds the money, taken days before" do
    @class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
    payment = taken
    @bank.transactions = [ Payments::Transaction.new(source_id: payment.intent_id, type: "PAYMENT", amount_cents: 6000, fee_cents: 248, currency: "SGD", at: Time.current) ]
    travel_to t("2026-12-16 09:05")
    2.times { jobs }
    assert_equal [ "charged", 6000 ], payment.reload.values_at(:status, :charged_cents)

    # Once a week the fees are looked at too, and a week of the list is read. This is one of the other days.
    JobRun.finished!(BooksJob::FEES, at: t("2026-12-15 00:00"))
    travel_to t("2026-12-18 09:43")
    assert_no_error_reported { BooksJob.perform_now }
  end

  test "she gives up the place, and only then HiCoach hears of the money taken days before: the comparison finds it" do
    intent = Payments::ClassApproval.new(@place, sarah, now: Time.current).start.fetch(:intent_id)
    payment = CardPayment.find_by!(intent_id: intent)
    payment.update!(status: "held", held_at: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.captured << [ intent, 6000 ]
    line = Payments::Transaction.new(source_id: intent, type: "PAYMENT", amount_cents: 6000, fee_cents: 248, currency: "SGD", at: Time.current)

    travel_to t("2026-12-14 23:00")
    leave
    2.times { jobs }
    assert_equal "returned", payment.reload.status
    back = payment.card_refunds.sole
    @bank.transactions = [ line, line.with(source_id: back.airwallex_id, type: "REFUND", amount_cents: -6000, fee_cents: 0, at: Time.current) ]
    JobRun.finished!(BooksJob::FEES, at: t("2026-12-14 00:00"))
    travel_to t("2026-12-16 07:43")
    assert_no_error_reported { BooksJob.perform_now }
  end

  test "she gives up the place in time: all of it goes back to her card, once, and she is told" do
    payment = taken
    jobs
    assert_empty sent_back, "the place is still hers"
    assert_equal "The place is cancelled. Daniel has been told.", leave, "the page under it says the rest"
    assert_equal "The S$60 already taken from your card goes back to it.", said_on_page
    assert_equal "S$60 charged to your card", Student::PaymentLine.new(GroupClassPlace.find(@place.id), sarah).call
    spent = -> { Admin::Students::Page.new(User.find(sarah.id), now: Time.current).spent_cents }
    assert_all_back(payment)
    assert_equal "S$60 charged to your card, S$60 is going back", Student::PaymentLine.new(@place.reload, sarah).call
    assert_equal 0, spent.call, "it was never spent"
    @bank.refund_becomes(CardRefund.last.airwallex_id, "SETTLED")
    CardRefundsJob.perform_now
    assert_equal "The S$60 already taken from your card went back to it.", said_on_page
    travel_to t("2026-12-17 08:00")
    assert_equal "The S$60 already taken from your card went back to it.", said_on_page, "after the class too"
    assert_nil said_on_page(users(:marcus))
    assert_includes Admin::ClassPlaceMoney.new(GroupClassPlace.find(@place.id)).lines.map(&:label), "Left over, goes back to the card"
  end

  test "a charge asked for less without hearing back, and Airwallex had taken all that was held: all of it goes back" do
    ClassPaymentsJob.perform_now
    payment = @place.card_payments.sole
    assert_equal [ "held", 6000 ], payment.values_at(:status, :amount_cents)
    payment.update!(charged_cents: 4000)
    @bank.intent_becomes(payment.intent_id, "SUCCEEDED")
    @bank.captured << [ payment.intent_id, 6000 ]
    leave
    assert_all_back(payment)
  end

  test "her bank is asked about it after it went back: staff read that it was sent back already" do
    payment = taken
    leave
    assert_all_back(payment)
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 6000)
    assert_equal "this money paid for nothing, so nothing comes off the coach's wallet; S$60 was already sent back, so say that in the answer at Airwallex",
                 Payments::Chargeback.note(Payments::Chargeback.new("dst_1", now: Time.current).call)
  end

  test "the coach cancels the class: it goes back, and the class's page says so" do
    payment = taken
    GroupClasses::Cancel.new(daniel, @class, reason: "other", scope: "this_class", now: Time.current, note: "Court closed").call
    assert_match(/Nobody is charged\..*The S\$60 already taken from your card goes back to it\.\z/, GroupClasses::Page.new(@class.reload, sarah, now: Time.current).intro)
    assert_all_back(payment)
  end

  test "she gives it up and then the coach cancels the class: the page still says it, once" do
    taken
    leave
    GroupClasses::Cancel.new(daniel, @class, reason: "other", scope: "this_class", now: Time.current, note: "Court closed").call
    page = GroupClasses::Page.new(@class.reload, sarah, now: Time.current)
    assert_includes page.intro, "The S$60 already taken from your card goes back to it."
    assert_nil page.money_back_line
  end

  test "the refund didn't go through and staff settled it another way: nothing more is promised" do
    taken
    leave
    2.times { jobs }
    CardRefund.last.update!(status: "failed", failure_reason: "refused")
    assert_equal "The S$60 already taken from your card goes back to it.", said_on_page, "staff send it again"
    CardRefund.last.update!(settled_at: Time.current, settled_by: users(:marcus), settled_note: "Paid by PayNow")
    assert_nil said_on_page
  end

  test "the place is given up because it has no hold: it goes back, and the email doesn't say that nothing was charged" do
    payment = taken(kept: false)
    travel_to t("2026-12-15 08:00")
    GroupClasses::PlaceLost.new(@place, now: Time.current).call
    told = Notification.find_by!(user: sarah, kind: "class_place_lost")
    assert_match(/so the place is given up\. The S\$60 already taken from your card goes back to it\./, Emails::UrgentClass.new(told).message.lines.first)
    assert_no_match(/checking|charged/, Notification.find_by!(user: daniel.user, kind: "class_place_lost").body)
    assert_all_back(payment)
  end

  test "the place is given up while her bank has the money: nothing goes back by itself, so the email names it" do
    payment = taken(kept: false)
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 6000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    travel_to t("2026-12-15 08:00")
    GroupClasses::PlaceLost.new(@place, now: Time.current).call
    told = Notification.find_by!(user: sarah, kind: "class_place_lost")
    assert_match(/But S\$60 was taken from your card for it\. HiCoach is sorting it out\.\z/, Emails::UrgentClass.new(told).message.lines.first)
    3.times { jobs }
    assert_empty sent_back
  end

  test "its record is closed while she still owes for the place: it isn't sent, as it can pay that, and goes back once that is paid another way" do
    payment = taken(kept: false)
    travel_to t("2026-12-15 20:00")
    leave
    travel_to t("2026-12-16 09:05")
    owed = UnpaidCharge.create!(group_class_place: @place, payer: sarah, amount_cents: 6000, reason: "declined")
    payment.update!(status: "released", settled_at: Time.current)
    2.times { Payments::PlaceMoneyBack.call(now: Time.current) }
    assert_equal [ 0, 1 ], [ CardRefund.count, LeftOverPayment.open.count ]

    owed.update!(paid_at: Time.current)
    2.times { Payments::PlaceMoneyBack.call(now: Time.current) }
    assert_equal [ [ payment.id, 6000 ] ], CardRefund.pluck(:card_payment_id, :amount_cents)
    assert_equal "returned", payment.reload.status
  end

  test "somebody gave it back at Airwallex by hand first: HiCoach doesn't send it a second time, and staff look at it" do
    payment = taken
    @bank.refund_in_web_app(payment.intent_id, 6000)
    leave
    3.times { jobs }
    assert_equal [ [ payment.intent_id, 6000 ] ], sent_back
    assert_match(/S\$60 of this payment was given back at Airwallex by hand/, CardRefund.waiting_for_staff.sole.failure_reason)
  end

  test "Airwallex's message never came: the job finds the money when the hold can't be let go" do
    intent = Payments::ClassApproval.new(@place, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.captured << [ intent, 6000 ]
    leave
    assert_all_back(CardPayment.find_by!(intent_id: intent))
  end

  test "her bank was asked about it: nothing is sent while the bank decides or once it took the money, and it goes back if HiCoach wins" do
    payment = taken
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 6000)
    dispute = Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_empty dispute.coach_earnings
    assert_equal "The place is cancelled. Daniel has been told.", leave, "it isn't promised while the bank decides"
    jobs
    assert_equal "this money paid for nothing, so nothing comes off the coach's wallet; wait until the dispute is over, then settle it on the Unpaid page if it is still there",
                 Payments::Chargeback.note(dispute.reload)
    assert_empty sent_back
    left = LeftOverPayment.open.sole
    assert left.why_not_settle
    assert_match(/\ASarah disputed this payment with the bank \(see Disputes\)\. Wait until the dispute is over/, left.bank_note)

    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 6000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_all_back(payment)
  end

  { 6000 => "The bank gave Sarah S$60 of this payment back (see Disputes), so nothing is left to give back. Mark it settled",
    2000 => "The bank gave Sarah S$20 of this payment back (see Disputes). S$40 is still Sarah's, so settle that by hand" }.each do |cents, note|
    test "her bank took #{Copy.money(cents)} of it back, and then she leaves: nothing is sent, and staff read what the bank did" do
      payment = taken
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: cents)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      leave
      jobs
      assert_empty sent_back
      left = LeftOverPayment.open.sole
      assert_equal [ note, nil ], [ left.bank_note, left.why_not_settle ]
    end
  end

  # M148: what staff gave her while the bank had the rest doesn't go to the card as well.
  [ true, false ].each do |at_airwallex|
    test "her bank took S$20, staff gave her the S$40 #{at_airwallex ? "at Airwallex" : "by PayNow"}, and HiCoach wins after all: only S$20 goes back to the card" do
      payment = taken
      bank = ->(status) do
        @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 2000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        travel 1.hour
      end
      bank.("LOST")
      leave
      jobs
      @bank.refund_in_web_app(payment.intent_id, 4000) if at_airwallex
      LeftOverPayment.open.sole.settle(by: users(:nina))
      travel 1.hour
      capture_error_reports(Payments::Chargeback::CameBack) { bank.("WON") }
      assert_equal "The S$20 already taken from your card goes back to it.", said_on_page
      3.times { jobs }
      assert_equal [ *([ 4000 ] if at_airwallex), 2000 ], sent_back.map(&:last)
      assert_equal [ "returned", 0, 0 ], [ payment.reload.status, LeftOverPayment.open.count, CardRefund.waiting_for_staff.count ]
    end
  end

  test "her bank decided twice, once for her and once for HiCoach: staff read only what it gave her" do
    payment = taken
    { "dst_1" => [ "LOST", 2000 ], "dst_2" => [ "WON", 4000 ] }.each do |id, (status, cents)|
      @bank.dispute_becomes(id, intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
      Payments::Chargeback.new(id, now: Time.current).call
    end
    leave
    jobs
    assert_match(/\AThe bank gave Sarah S\$20 of this payment back .* S\$40 is still Sarah's/, LeftOverPayment.open.sole.bank_note)
  end

  test "money taken for a lesson where it was only to be held isn't sent back by this: staff have it" do
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
    payment = CardPayment.create!(lesson: lesson, payer: sarah, payment_card: PaymentCard.find_by!(user: sarah), amount_cents: 8000, charged_cents: 8000,
                                  status: "released", intent_id: "int_lesson", settled_at: Time.current)
    LeftOverPayment.record(payment, 8000, LeftOverPayment::ONLY_HELD)
    jobs
    assert_empty sent_back
    assert_equal [ payment ], LeftOverPayment.open.map(&:card_payment)
  end

  test "marked settled by staff first: it isn't sent; on its way to the card first: it can't be marked" do
    taken(kept: false)
    LeftOverPayment.sole.settle(by: users(:nina))
    leave
    jobs
    assert_empty sent_back

    LeftOverPayment.sole.update!(settled_at: nil, settled_by: nil)
    jobs
    assert_not LeftOverPayment.sole.settle(by: users(:nina))
    assert_equal [ 1, false ], [ sent_back.size, LeftOverPayment.sole.settled? ]
  end

  test "\"Settled\" is taken back after she gave up the place: it goes to her card, once" do
    payment = taken(kept: false)
    left = LeftOverPayment.sole
    left.settle(by: users(:nina))
    leave
    jobs
    assert_empty sent_back
    assert left.goes_back_by_itself?

    left.reload.unsettle
    assert_all_back(payment)
  end

  test "\"Settled\" isn't taken back once what she owed is marked as paid to HiCoach: the money doesn't go to the card as well" do
    taken(kept: false)
    travel_to t("2026-12-16 09:05")
    owed = UnpaidCharge.create!(group_class_place: @place, payer: sarah, amount_cents: 6000, reason: "declined")
    left = LeftOverPayment.sole
    left.settle(by: users(:nina))
    staff = StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true).user
    Payments::Unpaid.mark_paid(owed, to: "hicoach", by: staff, now: Time.current)
    assert_equal 1, CoachEarning.where(group_class_place: @place).count

    error = assert_raises(Admin::Refused) { left.reload.unsettle }
    assert_equal "What Sarah Koh owed for this class is marked as paid to HiCoach, so \"Settled\" can't be taken back here. Tell Joshua.", error.message
    jobs
    assert_empty sent_back
    assert left.reload.settled?
  end

  test "she joins again after it went back: the card is held as for any place" do
    payment = taken
    leave
    assert_all_back(payment)
    @place.reload.update!(status: "confirmed")
    ClassPaymentsJob.perform_now
    assert_equal [ 6000 ], @bank.held.map(&:last)
    assert_equal [ "held", "returned" ], @place.card_payments.pluck(:status).sort

    # Given up a second time, only the new hold is let go: the S$60 of before isn't promised again.
    travel 1.hour
    assert_equal "The place is cancelled. Daniel has been told.", GroupClasses::Leave.new(@class.reload, sarah, learner_id: @place.learner_id, scope: "this_class", now: Time.current).then { _1.notice(_1.call) }
  end

  test "she joins again after it went back, and the coach cancels the class: the S$60 of before isn't promised again" do
    payment = taken
    leave
    assert_all_back(payment)
    @place.reload.update!(status: "confirmed", cancelled_at: nil)
    travel 1.hour
    GroupClasses::Cancel.new(daniel, @class.reload, reason: "other", scope: "this_class", now: Time.current, note: "Court closed").call
    intro = GroupClasses::Page.new(@class.reload, sarah, now: Time.current).intro
    assert_match(/Nobody is charged\./, intro)
    assert_no_match(/goes back/, intro)
  end

  test "she joins again after it went back, and the card says no at the end of the class: her page and History name what is still to pay" do
    @class.places.create!(learner: learners(:marcus), payer: users(:marcus), status: "confirmed")
    give_card(users(:marcus))
    payment = taken
    leave
    assert_all_back(payment)
    @place.reload.update!(status: "confirmed")
    ClassPaymentsJob.perform_now
    @bank.intent_becomes(@place.card_payments.find_by!(status: "held").intent_id, "CANCELLED")
    @bank.decline_with = "card_declined"
    travel_to t("2026-12-16 09:05")
    3.times { jobs }
    owed = UnpaidCharge.owing.find_by!(group_class_place: @place)
    line = -> { Student::PaymentLine.new(GroupClassPlace.find(@place.id), sarah).then { [ _1.call, _1.short ] } }
    assert_equal [ "S$60 charged to your card, S$60 is going back, S$60 not paid yet", "S$60, S$60 going back, S$60 to pay" ], line.call

    owed.update!(paid_at: Time.current, paid_to: "hicoach")
    assert_equal [ "S$60 charged to your card, S$60 is going back, S$60 paid to HiCoach", "S$60, S$60 going back, S$60" ], line.call
  end

  test "she gives up the place late: the money pays for that after the class, on a card that says no by then too, and nothing goes back" do
    @class.places.create!(learner: learners(:marcus), payer: users(:marcus), status: "confirmed")
    give_card(users(:marcus))
    payment = taken
    travel_to t("2026-12-15 20:00")
    assert_equal "The place is cancelled. Daniel has been told.", leave
    3.times { jobs }
    assert_empty sent_back
    @bank.decline_with = "card_declined"
    travel_to t("2026-12-16 09:05")
    3.times { jobs }
    assert_empty sent_back
    assert_equal [ "charged", 6000 ], payment.reload.values_at(:status, :charged_cents)
    assert_equal [ 5684 ], CoachEarning.where(group_class_place: @place).pluck(:amount_cents)
    assert_nil @place.reload.unpaid_charge
  end

  test "the late cancellation was paid with another card meanwhile: it goes back, once" do
    payment = taken(kept: false)
    travel_to t("2026-12-15 20:00")
    leave
    @place.card_payments.create!(payer: sarah, payment_card: payment.payment_card, amount_cents: 6000, charged_cents: 6000, status: "charged", intent_id: "int_2", settled_at: Time.current)
    assert_all_back(payment)
  end

  test "somebody still joining keeps it: the job doesn't send it back meanwhile" do
    taken
    @place.update!(status: "paying")
    Payments::PlaceMoneyBack.call(now: Time.current)
    assert_equal 0, CardRefund.count
  end

  test "rain before the class began: it goes back, once, and the class is settled" do
    payment = taken
    travel_to t("2026-12-16 08:05")
    @class.update!(weather_stopped_at: @class.starts_at, weather_played_minutes: 0)
    travel_to t("2026-12-16 09:05")
    assert_all_back(payment)
    assert_not_nil @class.reload.settled_at
  end

  test "rain, it went back, and then her bank is asked about it: the class's screen says nothing of Daniel's wallet, which it never was in" do
    payment = taken
    travel_to t("2026-12-16 08:05")
    @class.update!(weather_stopped_at: @class.starts_at, weather_played_minutes: 0)
    travel_to t("2026-12-16 09:05")
    assert_all_back(payment)
    %w[REQUIRES_RESPONSE LOST].each do |status|
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 6000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      assert_equal [ nil ], GroupClasses::Details.call(@class.reload, now: Time.current)[:students].pluck(:dispute_line)
    end
    assert_empty CoachEarning.where(group_class_place: @place)
  end

  test "Daniel didn't show up: it goes back, once, and the class is settled" do
    payment = taken
    travel_to t("2026-12-16 08:12")
    NoShows::Report.new(sarah, @place, now: Time.current).call
    NoShows::Answer.new(@place.reload, agree: true, now: Time.current, by: daniel.user).call
    travel_to t("2026-12-16 09:05")
    assert_all_back(payment)
    assert_not_nil @class.reload.settled_at
  end

  test "money that was owed and came twice stays with staff" do
    LeftOverPayment.record(taken(kept: false).tap { LeftOverPayment.delete_all }, 6000, "another payment has already paid for it")
    leave
    jobs
    assert_empty sent_back
    assert_equal 1, LeftOverPayment.open.count
  end
end
