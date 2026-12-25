require "test_helper"
require "support/at_once"

# Two things at the same moment that touch one lesson, one place, one hour of credit or one coach's money. Both have
# read what there is and wait for the coach's lock (or one of them for Airwallex) when the other goes ahead, so the
# second acts on what is no longer so unless it looks again. Whichever goes first, one of them wins, the other is
# refused or does nothing, and the sums are right (Books).
#
# Every pair, at every place they can meet: test/slow/at_the_same_moment.rb. Those with a test of their own beside
# their service (*_locks_test.rb, coach/money_at_once_test.rb) aren't here.
class AtTheSameMomentTest < ActiveSupport::TestCase
  include AtOnce

  CANCELLED = "This lesson is already cancelled.".freeze

  test "two students' requests for one time accepted at once: one is booked, the other declined and its hold let go" do
    ask(@ann, "2027-01-07 10:00")
    ask(@ben, "2027-01-07 10:30")
    accept = ->(lesson) { -> { Requests::AcceptBooking.new(mia, lesson, now: now).call } }
    assert_equal [ 1, 2 ], at_once(accept.(anns), accept.(bens)).then { [ _1.count(:done), _1.size ] }
    assert_equal %w[confirmed declined], Lesson.pluck(:status).sort
    assert_books("2027-01-07 12:00")
    assert_equal 1, @bank.captured.size
  end

  test "a request is accepted, and runs out, as the student takes it back: it is taken back and nothing else" do
    ask(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 09:00")
    request = anns
    answers = at_once(-> { Requests::TakeBack.new(ann, Lesson.find(request.id), now: now - 1).call },
                      -> { Requests::AcceptBooking.new(mia, request, now: now - 1).call }, -> { Requests::Lapse.new(now: now).call })
    # In the order they finished, which can be any: who won is what the lesson says.
    assert_equal({ :done => 2, Copy.refusal("not_waiting") => 1 }, answers.tally)
    assert_equal [ "cancelled", [ "request_withdrawn" ] ], [ anns.status, Cancellation.pluck(:reason) ]
    assert_books("2027-01-07 12:00")
    assert_empty @bank.captured
  end

  test "Approve pressed twice at once for an owed lesson whose payment the bank has approved: it is paid once" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:01")
    anns.update!(status: "completed")
    anns.card_payments.open.each { Payments::ReleaseHold.new(_1, now: now).call }
    UnpaidCharge.create!(lesson: anns, payer: @ann, amount_cents: 8000, reason: "needs_approval")
    press = -> { Payments::Approval.new(anns, ann, now: now).start }
    intent = press.call.fetch(:intent_id)
    @bank.approve(intent)
    let_go = @bank.released.dup
    # The second finds the hold that the first is taking the money of.
    assert_equal({ "S$80 paid. Thank you." => 1, Copy.refusal("nothing_to_approve") => 1 }, as_the_card_is_held(press, press, asking: :capture).tally)
    assert_equal [ [ [ intent, 8000 ] ], let_go, 1 ], [ @bank.captured, @bank.released, CoachEarning.where(lesson: anns).count ]
  end

  test "one hour of credit and two lessons asked for at once: it pays for one, the card for the other" do
    CreditBatch.create!(payer: @ann, coach_profile: @mia, sport: @tennis, minutes: 60, source: "waiver", added_at: now, expires_on: Date.new(2027, 12, 1),
                        lesson: ask(@ben, "2027-01-08 10:00"))
    assert_equal [ :done, :done ], at_once(-> { ask(ann, "2027-01-07 10:00") }, -> { ask(ann, "2027-01-07 14:00") })
    assert_equal [ 0, 60 ], Lesson.where(payer: @ann).pluck(:reserved_credit_minutes).sort
    Lesson.where(payer: @ann).each { Requests::AcceptBooking.new(mia, _1, now: now).call }
    assert_books("2027-01-08 12:00")
    assert_equal [ 8000 ], @bank.captured.map(&:last)
  end

  test "the lesson is cancelled, or the account switched off, as the holds job asks for its hold: the hold is let go" do
    [ [ @ann, -> { Lessons::CancelByStudent.new(ann, anns, scope: "this_lesson", now: now).call } ],
      [ @ben, -> { Admin::AccountSwitches.off(ben, reason: "Asked to", by: staff, now: now) } ] ].each_with_index do |(user, act), i|
      travel_to t("2027-01-05 09:00")
      start = "2027-01-#{13 + i} 10:00"
      ask(user, start)
      accept(user, start)
      travel_to t("2027-01-#{8 + i} 10:00")
      assert_equal [ :done, :done ], as_the_card_is_held(-> { CardHoldsJob.perform_now }, act)
    end
    assert_equal %w[cancelled cancelled], Lesson.pluck(:status)
    assert_books("2027-01-14 12:00")
    assert_equal [ [], [] ], [ @bank.held, @bank.captured ]
  end

  test "two calls at once for one lesson's hold, the second waiting as the first makes the payment: the card is asked once" do
    travel_to t("2027-01-05 09:00")
    ask(@ann, "2027-01-13 10:00")
    accept(@ann, "2027-01-13 10:00")
    travel_to t("2027-01-08 10:00")
    @answers = Queue.new
    arrived, go, asked = Queue.new, gate, Queue.new
    @bank.singleton_class.define_method(:create_payment) do |**options|
      arrived << true
      go.pop
      super(**options)
    end
    @bank.singleton_class.define_method(:confirm_hold) { |*args, **options| (asked << args.first) && super(*args, **options) }
    calls = Array.new(2) { side { Payments::PlaceHold.new(anns, now: now).call } }
    assert arrived.pop(timeout: 5)
    wait_until("the other waits for the payment") { waiting_for_a_row.positive? }
    go << true
    assert_equal [ :done, :done ], answers(*calls)
    assert_equal [ [ "held", asked.pop ] ], CardPayment.pluck(:status, :intent_id)
    assert_equal [ 0, 1 ], [ asked.size, @bank.held.size ]
  end

  test "two runs at once of the jobs that place the holds: her bank wants to approve them, and she is told once for each" do
    @bank.asks_first << @ann.airwallex_customer_id
    group_class = class_of_two("2027-01-13 14:00")
    [ @ann, @ben ].each { joins(group_class, _1).call }
    ask(@ann, "2027-01-13 10:00")
    accept(@ann, "2027-01-13 10:00")
    travel_to t("2027-01-08 10:00")
    assert_equal [ :done, :done ], as_the_notice_is_written(-> { CardHoldsJob.perform_now })
    assert_equal [ :done, :done ], as_the_notice_is_written(-> { ClassPaymentsJob.perform_now })
    assert_equal({ "lesson_needs_approval" => 1, "class_needs_approval" => 1 }, Notification.where("kind LIKE '%_needs_approval'").group(:kind).count)
    # She doesn't, so a day before they start she loses both. Ben's place stays: the check for too few students counts as done.
    group_class.update!(night_checked_at: now)
    travel_to t("2027-01-12 14:00")
    assert_books("2027-01-13 16:00")
    assert_equal [ [], [ 6000 ] ], [ @bank.held, @bank.captured.map(&:last) ]
  end

  test "two runs at once of the job that places the holds: a missing card, and a hold lost close to the lesson, are told once" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    asks = -> { Payments::CardGrace.remind(ann, { anns => { pay_now: true, amount_cents: 8000 } }, now) }
    assert_equal [ :done, :done ], as_the_notice_is_written(asks)
    assert_equal 1, Notification.where(kind: "lesson_card_missing").count

    lost = anns.card_payments.sole
    assert_equal [ :done, :done ], as_the_notice_is_written(-> { Payments::AskCoach.new(anns, CardPayment.find(lost.id)).call })
    assert_equal [ @ann.id, @mia.user_id ].sort, Notification.where(kind: "lesson_hold_lost").pluck(:user_id).sort
  end

  test "staff mark a lesson paid outside the app as she presses Pay now: it is paid one way, and Mia earns once" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    @bank.intent_becomes(anns.card_payments.sole.intent_id, "CANCELLED")
    @bank.declines << @ann.airwallex_customer_id
    travel_to t("2027-01-07 11:00")
    CardChargesJob.perform_now
    @bank.declines.clear
    as_the_card_is_held(-> { Payments::Unpaid.pay(ann, now: now) }, -> { Payments::Unpaid.mark_paid(UnpaidCharge.sole, to: "hicoach", by: staff, now: now) })
    assert_books("2027-01-07 13:00")
    assert_equal 1, CoachEarning.where(lesson: anns).count
    assert_equal UnpaidCharge.sole.paid_to ? [] : [ 8000 ], @bank.captured.map(&:last)
  end

  def ann_buys_an_hour
    CreditBatch.create!(payer: @ann, coach_profile: @mia, sport: @tennis, minutes: 60, source: "waiver", added_at: now, expires_on: Date.new(2027, 12, 1),
                        lesson: ask(@ben, "2027-01-08 10:00"))
  end

  test "Airwallex is slow to take the money of a lesson that ended, as credit comes and the job runs again: the card pays, and the credit stays" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:01")
    again = lambda do
      ann_buys_an_hour
      CardChargesJob.perform_now
    end
    assert_equal [ :done, :done ], as_the_card_is_held(-> { CardChargesJob.perform_now }, again, asking: :capture)
    assert_equal [ "completed", 0, [ 8000 ] ], [ anns.status, anns.reserved_credit_minutes, @bank.captured.map(&:last) ]
    assert_books("2027-01-07 13:00")
    assert_equal [ 0, 1 ], [ CreditUse.count, CoachEarning.where(lesson: anns).count ]
  end

  test "a run about to take the money, as credit comes and another run gives it to the lesson: the credit pays, and the card isn't charged" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:01")
    charge = Payments::Charge.new(anns, now: now)
    assert charge.credit_first
    # The other run comes when this one has settled the lesson's credit and hasn't asked Airwallex yet.
    charge.define_singleton_method(:still_owed?) { super().tap { @other_run.call } }
    credit_comes = lambda do
      ann_buys_an_hour
      CardChargesJob.perform_now
    end
    charge.instance_variable_set(:@other_run, credit_comes)
    assert_raises(Payments::Unavailable) { charge.call }
    assert_equal [ "completed", 60, [] ], [ anns.status, anns.reserved_credit_minutes, @bank.captured ]
    assert_books("2027-01-07 13:00")
    assert_equal [ [], %w[released] ], [ @bank.captured, anns.card_payments.pluck(:status) ]
  end

  test "a run whose hold is only begun, as credit comes and another run is giving it to the lesson: the credit pays, and the card isn't charged" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:01")
    # The hold is gone, and Airwallex didn't answer when a new one was asked for.
    lost = anns.card_payments.sole
    @bank.intent_becomes(lost.intent_id, "CANCELLED")
    Payments::Sync.new(lost, now: now).call
    @bank.stub(:confirm_hold, ->(*, **) { raise Payments::Unavailable, "timeout" }) do
      assert_raises(Payments::Unavailable) { Payments::PlaceHold.new(anns, now: now).call }
    end
    assert_equal %w[released starting], anns.card_payments.pluck(:status).sort

    charge = Payments::Charge.new(anns, now: now)
    assert charge.credit_first
    ann_buys_an_hour
    @answers = Queue.new
    given, go = Queue.new, gate
    make = Credits::Settle.method(:new)
    stops = lambda do |*args, **options|
      settle = make.call(*args, **options)
      if Thread.current[:held_up]
        Thread.current[:held_up] = false
        settle.define_singleton_method(:call) { super().tap { (given << true) && go.pop } }
      end
      settle
    end
    Credits::Settle.stub(:new, stops) do
      # The credit is given, and not yet saved, as the first run goes on.
      other = side do
        Thread.current[:held_up] = true
        CardChargesJob.perform_now
      end
      assert given.pop(timeout: 5), "no credit was given"
      first = side { charge.call rescue Payments::Unavailable }
      wait_until("the first is done, or waits") { !first.alive? || waiting_for_a_row.positive? }
      go << true
      assert_equal [ :done, :done ], answers(other, first)
    end
    assert_equal [ "completed", 60, [] ], [ anns.status, anns.reserved_credit_minutes, @bank.captured ]
    assert_books("2027-01-07 13:00")
    assert_empty @bank.captured
  end

  # What is saved between the card's payment and the lesson's end settles the lesson's credit too: the payment itself, as
  # the weather credit waits for it, and the coach's answer about the weather.
  { "Mia reports it" => false, "Ann does, and Mia agrees as the card is charged" => true }.each do |said, answered_late|
    test "weather stops a lesson (#{said}) and a package is bought as the card is charged: the lesson is paid once" do
      ask(@ann, "2027-01-07 10:00")
      accept(@ann, "2027-01-07 10:00")
      travel_to t("2027-01-07 10:30")
      if answered_late then Weather::StudentReport.new(ann, anns, stopped_at: now, now: now).call
      else Weather::Report.new(mia, anns, stopped_at: now, now: now).call
      end
      travel_to t("2027-01-07 11:01")
      meanwhile = lambda do
        ann_buys_an_hour
        Weather::AnswerStudentReport.new(anns, agree: true, now: now).call if answered_late
      end
      assert_equal [ :done, :done ], as_the_card_is_held(-> { CardChargesJob.perform_now }, meanwhile, asking: :capture)
      assert_equal [ "completed", 0, [ 8000 ] ], [ anns.status, anns.reserved_credit_minutes, @bank.captured.map(&:last) ]
      assert_equal [ 0, [ 30 ] ], [ CreditUse.count, CreditBatch.where(source: "weather").pluck(:minutes) ]
      assert_books("2027-01-07 13:00")
    end
  end

  test "a run comes late to a lesson another run has ended as owed, and credit has come: none of it is kept for the lesson" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:01")
    late = Payments::Charge.new(anns, now: now)
    @bank.intent_becomes(anns.card_payments.sole.intent_id, "CANCELLED")
    @bank.declines << @ann.airwallex_customer_id
    CardChargesJob.perform_now
    ann_buys_an_hour
    assert_not late.credit_first
    assert_equal [ "completed", 0, 8000 ], [ anns.status, CreditUse.count, UnpaidCharge.owing.sole.amount_cents ]
  end

  test "a hold Airwallex has let go, as another run gives the lesson credit for all of it: no payment of nothing is begun" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:01")
    @bank.intent_becomes(anns.card_payments.sole.intent_id, "CANCELLED")
    charge = Payments::Charge.new(anns, now: now)
    assert charge.credit_first
    credit_comes = method(:ann_buys_an_hour)
    charge.define_singleton_method(:still_owed?) do
      super().tap do
        credit_comes.call
        CardChargesJob.perform_now
      end
    end
    assert_nil charge.call
    assert_equal [ "completed", 60, %w[released] ], [ anns.status, anns.reserved_credit_minutes, anns.card_payments.pluck(:status) ]
    assert_books("2027-01-07 13:00")
  end

  def class_of_two(start = "2027-01-07 10:00", repeats: false)
    params = { starts_at: t(start).iso8601, duration_minutes: 60, repeats: repeats, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    GroupClasses::Create.new(@mia, ActionController::Parameters.new(params), now: now).call
  end

  def joins(group_class, user) = -> { GroupClasses::Join.new(GroupClass.find(group_class.id), User.find(user.id), now: now, myself: true).call }

  def lower(cents) = -> { Lessons::EditDetails.new(mia, anns, ActionController::Parameters.new(hourly_rate_cents: cents), now: now).call }
  def cancel_late = -> { Lessons::CancelByStudent.new(ann, anns, scope: "this_lesson", now: now).call }

  # What was held and taken, what Mia earned, and how often Ann was told of a lower price, once she cancelled late as
  # Mia lowered it.
  def lowered_and_cancelled(first, second, answers)
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 08:00")
    CardHoldsJob.perform_now
    # In the order they finished, which can be any.
    assert_equal answers.tally, at_once(first, second).tally
    assert_books("2027-01-07 12:00")
    [ anns.card_payments.pluck(:amount_cents, :charged_cents), CoachEarning.pluck(:amount_cents), Notification.where(kind: "lesson_price_lowered").count ]
  end

  test "Mia lowers S$80 to S$60 just before Ann cancels late: S$60 is taken" do
    assert_equal [ [ [ 8000, 6000 ] ], [ 5684 ], 1 ], lowered_and_cancelled(lower(6000), cancel_late, [ :done, :done ])
  end

  test "Ann cancels late just before Mia lowers S$80 to S$60: the price stays, and S$80 is taken" do
    assert_equal [ [ [ 8000, 8000 ] ], [ 7612 ], 0 ], lowered_and_cancelled(cancel_late, lower(6000), [ :done, CANCELLED ])
  end

  test "Mia lowers the price as the card is asked to hold S$80: the hold stays, and S$60 is taken" do
    ask(@ann, "2027-01-13 10:00")
    accept(@ann, "2027-01-13 10:00")
    travel_to t("2027-01-08 10:00")
    assert_equal [ :done, :done ], as_the_card_is_held(-> { CardHoldsJob.perform_now }, lower(6000))
    assert_equal [ [ "held", 8000 ] ], anns.card_payments.pluck(:status, :amount_cents)
    assert_books("2027-01-13 12:00")
    assert_equal [ [ 6000 ], [ 5684 ] ], [ @bank.captured.map(&:last), CoachEarning.pluck(:amount_cents) ]
  end

  test "Mia lowers the price as S$80 is being taken for a late cancellation: it is refused, and S$80 stays paid" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 08:00")
    CardHoldsJob.perform_now
    Lessons::CancelByStudent.new(ann, anns, scope: "this_lesson", now: now).call
    @answers = Queue.new
    arrived, go = Queue.new, gate
    @bank.singleton_class.define_method(:capture) do |*args|
      arrived << true
      go.pop
      super(*args)
    end
    taking = side { CardChargesJob.perform_now }
    assert arrived.pop(timeout: 5), "the card was never charged"
    lowering = side(&lower(6000))
    wait_until("it is answered, or waits") { !lowering.alive? || waiting_for_a_row.positive? }
    go << true
    assert_equal [ :done, CANCELLED ].tally, answers(taking, lowering).tally
    assert_equal [ [ 8000 ], [ 7612 ], 8000 ], [ @bank.captured.map(&:last), CoachEarning.pluck(:amount_cents), anns.rate_cents ]
    assert_empty Notification.where(kind: "lesson_price_lowered")
  end

  test "two students join for the last place at once: one is in, and the other's hold is let go" do
    group_class = class_of_two
    joins(group_class, student("Cat")).call
    assert_equal [ :done, Copy.refusal("class_full_one") ].map(&:to_s), at_once(joins(group_class, @ann), joins(group_class, @ben)).map(&:to_s).sort_by { _1 == "done" ? 0 : 1 }
    assert_equal [ 2, 2 ], [ group_class.reload.joined, @bank.held.size ]
    assert_books("2027-01-07 12:00")
    assert_equal 2, @bank.captured.size
  end

  test "two students join a weekly class for its last place every week at once, one away for a week: one is in, with no place that week" do
    group_class = class_of_two(repeats: true)
    joins(group_class, student("Cat")).call
    [ @ann, @ben ].each { StudentHoliday.create!(learner: own(_1), set_by: _1, starts_on: "2027-01-14", ends_on: "2027-01-14") }
    assert_equal [ 1, 2 ], at_once(joins(group_class, @ann), joins(group_class, @ben)).then { [ _1.count(:done), _1.size ] }
    weeks = group_class.group_class_series.group_classes.order(:starts_at)
    assert_equal [ 2, 1 ], weeks.first(2).map(&:joined)
    assert_equal [ 2 ], weeks.drop(2).map(&:joined).uniq
    assert_equal 2, @bank.held.size
  end

  test "a week of a weekly class given up twice at once: only that week is, and nothing is charged" do
    group_class = class_of_two(repeats: true)
    joins(group_class, @ann).call
    second = group_class.group_class_series.group_classes.order(:starts_at).second
    leaves = -> { GroupClasses::Leave.new(GroupClass.find(second.id), ann, learner_id: own(@ann).id, scope: "this_class", now: now, shown_cost: "0").call }
    assert_equal [ Copy.refusal("class_no_place"), "done" ].sort, at_once(leaves, leaves).map(&:to_s).sort
    weeks = group_class.group_class_series.group_classes.order(:starts_at)
    assert_equal [ 1, 0, 1 ], weeks.first(3).map(&:joined)
    assert_empty GroupClassPlace.late
  end

  test "the waiting list gives the last place as another student joins: the one in line gets it" do
    group_class = class_of_two
    cat = student("Cat")
    [ cat, student("Dan") ].each { joins(group_class, _1).call }
    GroupClasses::JoinWaitingList.new(group_class, @ann, way: "automatic", now: now, myself: true).call
    GroupClasses::Leave.new(group_class, cat, learner_id: own(cat).id, scope: "this_class", now: now).call
    at_once(joins(group_class, @ben), -> { GroupClasses::GivePlaces.new(GroupClass.find(group_class.id), now: now).call })
    assert_equal %w[Ann Dan], group_class.places.confirmed.map { _1.payer.name.split.first }.sort
    assert_books("2027-01-07 12:00")
    assert_equal 2, @bank.captured.size
  end

  # Ann's lesson and Ben's have been withdrawn for, or can be. It is Sunday, and Ann's bank takes her payment back.
  def sunday
    [ [ @ann, "2027-01-05 11:00" ], [ @ben, "2027-01-06 11:00" ] ].each do |user, start|
      ask(user, start)
      accept(user, start)
      travel_to t(start) + 1.hour
      CardChargesJob.perform_now
    end
    travel_to t("2027-01-08 11:59")
    asked = Coach::Withdraw.new(mia, now: now).call
    travel_to t("2027-01-10 09:00")
    @bank.dispute_becomes("dst_ann", intent_id: anns.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    asked
  end

  test "her bank takes a payment back as staff send the payout and the coach withdraws: they send nothing of the old amount, and the wallet adds up" do
    asked = sunday
    earns = asked.amount_cents
    at_once(-> { Payments::Chargeback.new("dst_ann", now: now).call }, -> { Payouts::Approve.new(staff: staff, now: now).call },
            -> { Coach::Withdraw.new(mia, now: now).call })
    travel_to now + 3.minutes
    PayoutsJob.perform_now
    assert_empty @bank.payouts
    assert_equal -8000, CoachEarning.where(source: "chargeback").sole.amount_cents
    assert_equal earns * 2 - 8000, mia.withdrawals.sum(:amount_cents) + Coach::Wallet.available_cents(mia, now)
    assert_books("2027-01-10 12:00")
  end

  test "the job that renews a package run twice at once buys it once, and says it renews soon once" do
    bought = buy(@ann, package(2, 16_000), renew: true)
    ask(@ann, "2027-01-07 10:00")
    # Both read that nobody has been told, and then one of them writes it.
    bought.reload.update_columns(renew_notice_at: nil)
    renewing = Array.new(2) { Packages::Renew.new(PackagePurchase.find(bought.id), now: now).tap { |renew| renew.instance_variable_get(:@purchase).credit_batch } }
    renewing.each(&:call)
    assert_equal 1, Notification.where(kind: "package_renews_soon").count

    accept(@ann, "2027-01-07 10:00")
    ask(@ann, "2027-01-07 14:00")
    accept(@ann, "2027-01-07 14:00")
    at_once(*[ -> { RenewPackageJob.perform_now(bought.id) } ] * 2)
    assert_equal [ 16_000, 16_000 ], @bank.captured.map(&:last)
    assert_books("2027-01-07 16:00")
  end

  # Ann disagreed about her S$80 lesson. Staff give all of it back, as Mia gives her the hour as credit.
  { "Mia gives credit back, then staff give the money back" => %i[credit money], "staff give the money back, then Mia credit" => %i[money credit] }.each do |what, order|
    test "#{what}: Ann gets S$80 once, and no credit is left" do
      ask(@ann, "2027-01-05 13:00")
      accept(@ann, "2027-01-05 13:00")
      travel_to t("2027-01-05 14:05")
      CardChargesJob.perform_now
      id = anns.id
      Disagreements::Write.new(anns, user: ann, side: "student", text: "We played for 20 minutes.", now: now).call
      acts = {
        credit: -> { Waivers::Set.new(mia, Lesson.find(id), minutes: 60, now: now).call },
        money: -> { Disagreements::Decide.new(Disagreement.sole, choice: "refunded-60", decision: "Half was played.", by: staff, now: now).call }
      }
      expected = order == %i[credit money] ? [ :done, :done ] : [ :done, Copy.refusal("not_waivable") ]
      assert_equal expected.tally, at_once(*acts.values_at(*order)).tally
      assert_books("2027-01-08 12:00")
      assert_equal [ [ 8000 ], [ -8000, 7612 ], 0 ], [ @bank.refunds.values.map { _1[:amount_cents] }, earnings.pluck(:amount_cents).sort, CreditBatch.all.sum(&:left_minutes) ]
    end
  end

  test "one parent cancels a lesson as the other cancels it and accepts its new time: it is cancelled once and isn't moved" do
    chloe = Learner.create!(name: "Chloe Tan")
    [ @ann, @ben ].each { GuardianLink.create!(parent: _1, learner: chloe) }
    Requests::Book.new(@ann, @mia, times: [ t("2027-01-07 10:00") ], learner_id: chloe.id, now: now).call
    accept(@ann, "2027-01-07 10:00")
    move = Reschedules::Propose.new(mia, anns, starts_at: t("2027-01-07 15:00"), now: now).call
    lesson = anns
    cancels = ->(parent) { -> { Lessons::CancelByStudent.new(parent, Lesson.find(lesson.id), scope: "this_lesson", now: now).call } }
    answers = at_once(cancels.(ann), cancels.(ben),
                      -> { Reschedules::Answer.new(RescheduleRequest.find(move.id), by: ben, accept: true, now: now, starts_at: t("2027-01-07 15:00")).call })
    assert_equal [ :done, "This lesson is already cancelled.", Copy.refusal("not_waiting") ].sort_by(&:to_s), answers.sort_by(&:to_s)
    assert_equal [ "cancelled", t("2027-01-07 10:00"), 1 ], [ anns.status, anns.starts_at, Cancellation.count ]
    assert_not_includes %w[waiting accepted], move.reload.status
    assert_books("2027-01-07 17:00")
    assert_empty @bank.captured
  end

  # Ann's S$80 lesson at 10 am tomorrow, past free cancellation and less than 24 hours away. Whoever is first decides:
  # Mia gets a penalty point and nothing is charged, or Ann pays and Mia gets S$76.12.
  GONE = "This lesson is already cancelled."
  { "the coach cancels, then the student" => [ %i[mia_cancels ann_cancels], GONE, "coach", 1, "lesson_cancelled_by_coach", [] ],
    "the student cancels late, then the coach" => [ %i[ann_cancels mia_cancels], GONE, "student", 0, "lesson_cancelled_by_student", [ 7612 ] ],
    "the coach goes on holiday, then the student cancels" => [ %i[mia_is_away ann_cancels], GONE, "coach_holiday", 1, "coach_holiday", [] ],
    "the student cancels late, then the coach goes on holiday" => [ %i[ann_cancels mia_is_away], :done, "student", 0, "lesson_cancelled_by_student", [ 7612 ] ]
  }.each do |what, (acts, second, reason, points, told, earned)|
    test "#{what}, at the same moment: the first decides who pays, and one side is told, once" do
      ask(@ann, "2027-01-06 10:00")
      accept(@ann, "2027-01-06 10:00")
      travel_to t("2027-01-05 12:00")
      Notification.delete_all
      id = anns.id
      sides = {
        ann_cancels: -> { Lessons::CancelByStudent.new(ann, Lesson.find(id), scope: "this_lesson", now: now).call },
        mia_cancels: -> { Lessons::CancelByCoach.new(mia, Lesson.find(id), reason: "other", scope: "this_lesson", now: now).call },
        mia_is_away: -> { Holidays::Set.new(mia, starts_on: Date.new(2027, 1, 6), ends_on: Date.new(2027, 1, 6), now: now).call }
      }
      assert_equal [ :done, second ].tally, at_once(*sides.values_at(*acts)).tally
      assert_equal [ reason, points, [ told ] ], [ anns.cancellation.reason, PenaltyPoint.count, Notification.pluck(:kind) ]
      assert_books("2027-01-06 12:00")
      assert_equal earned, earnings.pluck(:amount_cents)
    end
  end

  test "a student books as the coach closes the account: nothing stays booked, and no card is held" do
    at_once(-> { Identity::CloseAccount.new(mia.user, now: now).close!("CLOSE") }, -> { ask(ann, "2027-01-07 10:00") })
    assert Identity::Access.closed?(mia.user)
    # Booked by one who had opened the page before: closed by the job that runs every minute (SwitchedOff.sweep).
    LapseRequestsJob.perform_now
    assert_empty Lesson.where(status: "waiting_for_coach")
    assert_books("2027-01-07 12:00")
    assert_empty @bank.held
  end

  # Ann's package of 2 hours for S$190 renews once it is all booked, and she buys the same package by hand (spec, "A
  # package that renews is paid once"). Whichever goes first, S$190 is taken once.
  def anns_package_is_used_up
    @package = package(2, 19_000)
    @first = buy(@ann, @package, renew: true)
    travel 11.minutes
    @bank.captured.clear
    @link = PackageLink.create!(coach_profile: @mia, package: @package)
    @open = PackagePurchase.find_by!(intent_id: Packages::Buy.new(@link, @ann, now: now, **yes_another(@package, @ann)).start[:intent_id]) if yield
    travel 1.minute
    book_for(@ann, "2027-01-07 10:00")
    book_for(@ann, "2027-01-08 10:00")
  end

  def renews = -> { Packages::Renew.new(PackagePurchase.find(@first.id), now: now).call }
  def buys = -> { Packages::Buy.new(PackageLink.find(@link.id), ann, now: now, **yes_another(@package, @ann)).call }

  def assert_package_paid_once
    assert_equal [ [ 19_000 ], [], 2 ], [ @bank.captured.map(&:last), @bank.held, PackagePurchase.paid.where(payer: @ann).count ]
    PackageCreditsJob.perform_now
    travel 1.hour
    PackageCreditsJob.perform_now
    assert_equal [ [ 19_000 ], [], [] ], [ @bank.captured.map(&:last), @bank.held, CardRefund.all.to_a ]
  end

  test "a package renews as the payment she approved by hand arrives, in either order: it is paid once" do
    2.times do |i|
      empty_the_database(but: [ Sport, Fee, RenewalSwitch ])
      Payments.gateway = @bank = Books::Bank.new
      @mia = coach("Mia Seah", "mia-seah")
      @ann = student("Ann")
      anns_package_is_used_up { true }
      @bank.approve(@open.intent_id)
      arrives = -> { Packages::Buy.settle(PackagePurchase.find(@open.id), now: now) }
      assert_equal [ :done, :done ], at_once(*[ renews, arrives ].rotate(i))
      assert_package_paid_once
      assert @open.reload.paid?
    end
  end

  test "a package's renewal is asking the card as she presses Pay for it: the press is refused" do
    anns_package_is_used_up { false }
    assert_equal [ Copy.refusal("package_renewing"), :done ], as_the_card_is_held(renews, buys)
    assert_package_paid_once
  end

  test "her press of Pay is asking the card as her last hours are booked and the package renews: it is paid once" do
    @package = package(2, 19_000)
    @first = buy(@ann, @package, renew: true)
    @bank.captured.clear
    @link = PackageLink.create!(coach_profile: @mia, package: @package)
    travel 11.minutes
    last_hours = lambda do
      travel 1.second
      book_for(@ann, "2027-01-07 10:00")
      book_for(@ann, "2027-01-08 10:00")
      renews.call
    end
    # Her press is refused while the renewal is still going on, or once it is done.
    refused, renewed = as_the_card_is_held(buys, last_hours).partition { _1 != :done }
    assert_equal [ :done ], renewed
    assert_includes [ Copy.refusal("package_renewing"), Copy.refusal("package_renewed") ], refused.sole
    assert_package_paid_once
    assert @first.reload.renewal.paid?
  end

  test "Mia accepts the request for her last hours as she buys the package by hand, and the renewal runs at once: it is paid once" do
    @package = package(2, 19_000)
    @first = buy(@ann, @package, renew: true)
    @bank.captured.clear
    @link = PackageLink.create!(coach_profile: @mia, package: @package)
    travel 11.minutes
    book_for(@ann, "2027-01-08 10:00")
    ask(@ann, "2027-01-07 10:00")
    accept = lambda do
      Requests::AcceptBooking.new(mia, Lesson.find_by!(payer: @ann, status: "waiting_for_coach"), now: now).call
      renews.call
    end
    as_the_card_is_held(buys, accept)
    assert_package_paid_once
  end
end
