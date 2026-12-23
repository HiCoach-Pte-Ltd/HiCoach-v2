require "test_helper"
require "support/at_once"

# Two things that lock the same rows in opposite orders can wait for each other for ever. PostgreSQL then stops one of
# them (ActiveRecord::Deadlocked) and undoes all it did. The pairs of the money code found to lock in opposite orders are
# here, on real threads, stopped where they could meet. What is owed and the card's charge: Payments::UnpaidLocksTest too.
#
# Nearly everything that moves money takes the coach's lock (CoachLock) before any row, so two of them never meet
# further down, whatever order each takes its rows in. What doesn't take it, and so can meet the others:
#
#   what a card pays is taken, or recorded      payment, then lesson or place, then what is owed
#   what a lesson or place leaves owed          what is owed, then lesson or place
#   staff cover a lesson, or mark it paid       what is owed, then lesson or place
#   a lesson ends (CardChargesJob)              lesson, credit, package, then the coach (of disputed credit only)
#   credit past its last day pays the coach     package
#
# The tests that end in a deadlock say what the app does today: nothing is lost or paid twice, as all of one side is
# undone and it is tried again. They are to change to "both go through" when the order is made one.
class LockOrderTest < ActiveSupport::TestCase
  include AtOnce

  DEADLOCK = "ActiveRecord::Deadlocked".freeze

  # Each side named here stops just before its nth call of target.name, until told to go on.
  def stopping(target, name, nth: 1, **sides)
    places = (sides[:at] || []).to_h { [ _1, [ Queue.new, gate ] ] }
    real = target.method(name)
    target.stub(name, lambda { |*args, **options, &block|
      place = places[Thread.current[:side]]
      if place && (Thread.current[:calls] = Thread.current[:calls].to_i + 1) == nth
        place.first << true
        place.last.pop
      end
      real.call(*args, **options, &block)
    }) { yield places }
  end

  # patient: PostgreSQL stops whichever has waited a second when it looks, so this side looks later and is never the
  # one stopped. Which one it is for real is chance.
  def as(side, patient: false, &work)
    on_its_own_connection do
      Thread.current[:side] = side
      connection = ActiveRecord::Base.connection
      connection.execute("SET deadlock_timeout = '20s'") if patient
      work.call
    ensure
      connection.execute("RESET deadlock_timeout") if patient
    end
  end

  def arrived(places, side) = assert(places.fetch(side).first.pop(timeout: 15), "#{side} never got there")
  def go_on(places, side) = places.fetch(side).last << true
  def one_waits = wait_until("the other waits for a row") { waiting_for_a_row == 1 }

  # A job that charges one after another reports the one that was stopped and goes on with the next (#1039).
  def deadlock_reported(&) = assert_error_reported(ActiveRecord::Deadlocked, &)

  def ended(*sides)
    assert sides.all? { _1.join(30) }, "they wait for each other for ever"
    ActiveRecord::Base.connection.clear_query_cache
    sides.map(&:value)
  end

  # What Airwallex holds for them is gone, and their card says no from now on.
  def card_fails(user, payment)
    @bank.intent_becomes(payment.intent_id, "CANCELLED")
    @bank.declines << user.airwallex_customer_id
  end

  def switched_off(user) = User.where(id: user.id).update_all(switched_off_at: now)
  def switched_on(user) = User.where(id: user.id).update_all(switched_off_at: nil)

  # --- lesson, credit and package, then the coach; the coach, then package -----------------------------

  test "a lesson of disputed credit ends as the bank's next message comes: a deadlock, and the next run finishes the lesson" do
    bought = buy(@ann, package(2, 16_000), renew: false)
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    says = ->(stage) { @bank.dispute_becomes("dst_1", intent_id: bought.reload.intent_id, stage: stage, status: "REQUIRES_RESPONSE", amount_cents: 16_000) }
    says.("RFI")
    Payments::Chargeback.new("dst_1", now: now).call
    travel_to t("2027-01-07 11:00")
    says.("CHARGEBACK")

    # The first is as the job settles the lesson's credit under the coach's lock, the second as it ends the lesson.
    job, message = stopping(Packages::Chargeback, :settle, nth: 2, at: [ :job ]) do |places|
      job = as(:job) { deadlock_reported { CardChargesJob.perform_now } }
      arrived(places, :job)
      message = as(:message, patient: true) { Payments::Chargeback.new("dst_1", now: now).call }
      one_waits
      go_on(places, :job)
      ended(job, message)
    end
    assert_equal [ :done, :done ], [ job, message ]
    assert_equal [ "confirmed", [ "reserved" ], 0 ], [ anns.status, anns.credit_uses.pluck(:status), earnings.where(lesson: anns).count ]

    CardChargesJob.perform_now
    assert_equal [ "completed", [ "used" ] ], [ anns.status, anns.credit_uses.pluck(:status) ]
    assert_equal [ bought.coach_cents / 2 ], earnings.where(source: "package_credit_used").pluck(:amount_cents)
  end

  # --- what is owed, then lesson or place; lesson or place, then what is owed ---------------------------

  test "a late cancellation is recorded as owed as staff pay the coach for it: a deadlock, and Mia earns once" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 09:00")
    cancel(@ann, "2027-01-07 10:00")
    card_fails(@ann, anns.card_payments.sole)

    assert_equal [ :done, :done ], recorded_and_covered(:record, -> { deadlock_reported { CardChargesJob.perform_now } }, -> { anns })
    charge = UnpaidCharge.sole
    assert_equal [ anns, true, false ], [ charge.lesson, charge.covered?, charge.paid? ]
    assert_equal [ [ "cancellation_charge", anns.fee.coach_receives_cents(8000) ] ], earnings.pluck(:source, :amount_cents)
    assert_owed_once("2027-01-07 12:00")
  end

  test "a place in a class is recorded as owed as staff pay the coach for it: a deadlock, and Mia earns once" do
    group_class = group_class("2027-01-07 10:00", weekly: false)
    join(group_class, @ann, @ben)
    place = -> { GroupClassPlace.find_by!(payer: @ann) }
    travel_to t("2027-01-07 11:00")
    card_fails(@ann, place.call.card_payments.sole)

    settling = -> { deadlock_reported { GroupClasses::Settle.new(GroupClass.find(group_class.id), now: now).call } }
    assert_equal [ :done, :done ], recorded_and_covered(:record_class, settling, place)
    assert_nil group_class.reload.settled_at, "the class waits for the next run"
    charge = UnpaidCharge.sole
    assert_equal [ place.call, true, false ], [ charge.group_class_place, charge.covered?, charge.paid? ]
    assert_equal 1, earnings.where(group_class_place: place.call).count
    assert_owed_once("2027-01-07 12:00")
  end

  # The charge that failed is about to be recorded when the account is switched off and staff pay the coach.
  def recorded_and_covered(name, charging, subject)
    stopping(Payments::Unpaid, name, at: %i[job staff]) do |places|
      job = as(:job, &charging)
      arrived(places, :job)
      switched_off(@ann)
      covering = as(:staff, patient: true) { SwitchedOff.cover(subject.call, by: staff, now: now) }
      arrived(places, :staff)
      go_on(places, :job)
      one_waits
      go_on(places, :staff)
      ended(job, covering)
    end
  end

  def assert_owed_once(over)
    switched_on(@ann)
    assert_books(over)
    assert_equal 1, UnpaidCharge.count
  end

  # --- the payment, then what is owed; what is owed, then the payment ------------------------------------

  test "credit pays what she owes as a payment she opened that instant goes through: a deadlock, and the message sent again finds it" do
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:00")
    card_fails(@ann, anns.card_payments.sole)
    CardChargesJob.perform_now
    @bank.declines.clear
    assert_equal [ 8000 ], UnpaidCharge.owing.pluck(:amount_cents)
    bought = PackagePurchase.create!(package: package(2, 16_000), coach_profile: @mia, sport: @tennis, payer: @ann, hours: 2, price_cents: 16_000,
                                     expiry_weeks: 52, payout: "per_lesson", status: "paid", paid_at: now, charged_cents: 16_000)
    CreditBatch.create!(payer: @ann, coach_profile: @mia, sport: @tennis, source: "package", package_purchase: bought, minutes: 120, added_at: now,
                        expires_on: Date.new(2027, 12, 1))
    message = nil

    # Credit has looked for payments to let go, found none, and has what is owed in hand.
    credit, first_try = stopping(Packages::Earn, :used, at: [ :credit ]) do |places|
      credit = as(:credit, patient: true) { CoachLock.with(mia) { Packages::PayOwed.call(PackagePurchase.find(bought.id), now: now) } }
      arrived(places, :credit)
      intent = Payments::Approval.new(anns, ann, now: now).start.fetch(:intent_id)
      @bank.approve(intent)
      @bank.intent_becomes(intent, "SUCCEEDED")
      message = -> { Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call }
      telling = as(:message, &message)
      one_waits
      go_on(places, :credit)
      ended(credit, telling)
    end
    assert_equal [ :done, DEADLOCK ], [ credit, first_try ]

    # Airwallex sends a message again until it is answered.
    message.call
    assert_equal [ true, "credit" ], UnpaidCharge.sole.then { [ _1.paid?, _1.paid_to ] }
    assert_equal [ [ "package_credit_used", bought.coach_cents / 2 ] ], earnings.pluck(:source, :amount_cents)
    # Her card was charged for a lesson credit had just paid for: staff have it on their list, once.
    assert_equal [ 8000 ], LeftOverPayment.pluck(:amount_cents)
  end

  # --- under the coach's lock: credit, then package; package, then credit --------------------------------

  # Ann's weekly lesson of 14 Jan, whose money was taken too early, is cancelled by a holiday, with every later one, so
  # the money is her credit and nothing uses it.
  # Removing the holiday turns the credit into the lesson's money again (package, then credit); her bank taking the
  # payment back takes the credit (credit, then package).
  def money_that_became_credit
    weekly_asked(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-09 09:00")
    week = Lesson.find_by!(payer: @ann, starts_at: t("2027-01-14 10:00"))
    intent = Payments::Approval.new(week, ann, now: now).start.fetch(:intent_id)
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
    Holidays::Set.new(mia, starts_on: Date.new(2027, 1, 14), ends_on: Date.new(2027, 2, 28), now: now).call
    assert_equal [ [ "taken_early", 60 ] ], CreditBatch.pluck(:source, :minutes)
    @bank.dispute_becomes("dst_1", intent_id: intent, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    [ week, -> { Payments::Chargeback.new("dst_1", now: now).call }, -> { Holidays::Change.new(CoachHoliday.sole, now: now).call } ]
  end

  # The second waits for the coach, not for a row the first has.
  def one_then_the_other(target, name, first, second)
    stopping(target, name, at: [ :first ]) do |places|
      one = as(:first, &first)
      arrived(places, :first)
      other = as(:second, &second)
      wait_until("the other waits for the coach's lock") { waiting_for_a_coach == 1 }
      assert_empty rows_in_hand
      go_on(places, :first)
      ended(one, other)
    end
  end

  test "her bank takes back money that became credit as the lesson is booked again: no deadlock, and the credit goes" do
    week, message, booked_again = money_that_became_credit
    assert_equal [ :done, :done ], one_then_the_other(CardDispute, :lock, message, booked_again)
    assert_equal [ "confirmed", "credited", 60 ], [ week.reload.status, week.card_payments.where.not(taken_early_at: nil).sole.status, CardDispute.sole.credit_minutes ]
    assert_equal 0, CreditBatch.sole.left_minutes
  end

  test "the lesson is booked again as her bank takes the money back: no deadlock, and the money is the lesson's" do
    week, message, booked_again = money_that_became_credit
    # The message looked the credit up before it had the lock, and by then the credit is gone. Airwallex sends it again.
    assert_equal [ :done, "ActiveRecord::InvalidForeignKey" ], one_then_the_other(LeftOverPayment, :find_by, booked_again, message)
    message.call
    assert_equal [ "confirmed", "held", 0 ], [ week.reload.status, week.card_payments.where.not(taken_early_at: nil).sole.status, CreditBatch.count ]
    assert_equal [ week ], CardDispute.all.map { _1.card_payment&.lesson }
  end

  # The tables a service has changed or locked rows of while it waits for a coach's lock.
  def rows_in_hand
    ActiveRecord::Base.uncached do
      ActiveRecord::Base.connection.select_values(<<~SQL)
        SELECT DISTINCT held.relation::regclass::text FROM pg_locks waiting
        JOIN pg_locks held ON held.pid = waiting.pid AND held.locktype = 'relation' AND held.granted AND held.mode IN ('RowShareLock', 'RowExclusiveLock')
        WHERE waiting.locktype = 'advisory' AND NOT waiting.granted
          AND waiting.database = (SELECT oid FROM pg_database WHERE datname = current_database())
          AND held.relation::regclass::text NOT LIKE 'pg_%'
      SQL
    end
  end

  # Batch, package, payment, lesson, what is owed and the wallet are each locked before and after another by these.
  test "what moves money waits for the coach with no row in hand, so the order of the rows after that can't matter" do
    bought = buy(@ann, package(4, 32_000), renew: false)
    [ [ @ann, "2027-01-06 10:00" ], [ @ben, "2027-01-06 14:00" ], [ @ann, "2027-01-20 10:00" ] ].each { |who, at| ask(who, at); accept(who, at) }
    travel_to t("2027-01-06 15:00")
    CardChargesJob.perform_now
    Disagreements::Write.new(lesson(@ben, "2027-01-06 14:00"), user: ben, side: "student", text: "We played for 20 minutes.", now: now).call
    disagreement = Disagreement.sole
    ask(@ben, "2027-01-07 10:00")
    accept(@ben, "2027-01-07 10:00")
    batch = CreditBatch.sole
    @bank.dispute_becomes("dst_1", intent_id: bought.reload.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 32_000)
    more = PackageLink.create!(coach_profile: @mia, package: package(3, 21_000))

    services = {
      "the bank's message about a package" => -> { Payments::Chargeback.new("dst_1", now: now).call },
      "a package bought, which pays what is owed" => -> { Packages::Buy.new(more, ben, now: now, auto_renew: false).call },
      "credit for the lessons booked" => -> { Credits::TopUp.call(CreditBatch.find(batch.id)) },
      "a disagreement decided" => -> { Disagreements::Decide.new(Disagreement.find(disagreement.id), choice: "refunded", decision: "Half was played.", by: staff, now: now).call },
      "staff covering a lesson" => -> { SwitchedOff.cover(lesson(@ben, "2027-01-07 10:00"), by: staff, now: now) },
      "a removed coach's credit paid back" => -> { Packages::PayBack.call(mia, now: now) },
      "a lesson cancelled" => -> { cancel(@ann, "2027-01-20 10:00") },
      "a withdrawal" => -> { Coach::Withdraw.new(mia, now: now).call }
    }
    @answers = Queue.new
    go = gate
    blocker = hold_lock_of(@mia, go)
    sides = services.map.with_index(1) do |(what, act), waiting|
      side(&act).tap do
        wait_until("#{what} waits for the coach's lock") { waiting_for_a_coach == waiting }
        assert_empty rows_in_hand, what
      end
    end
    go << true
    answers(blocker, *sides)
    assert_books("2027-01-20 12:00")
  end
end
