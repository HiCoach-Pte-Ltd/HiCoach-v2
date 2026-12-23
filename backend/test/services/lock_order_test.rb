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
#   staff cover an unpaid lesson, or mark it paid   what is owed, then lesson or place
#   credit past its last day pays the coach     package
#
# One pair still ends in a deadlock, and its test says so: nothing is lost or paid twice, as all of one side is undone
# and it is tried again. It is to change to "both go through" when the order is made one.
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

  # What the jobs report and go on after: a deadlock in one is such an error.
  def reported
    Rails.error.subscribe(errors = Errors.new)
    yield
    errors.all
  ensure
    Rails.error.unsubscribe(errors)
  end

  # The other has nothing of its own in hand while it waits, so neither can be waiting for it.
  def waits_with_nothing_in_hand(count = 1)
    wait_until("the other waits for the coach's lock") { waiting_for_a_coach == count }
    assert_empty rows_in_hand
  end

  def switched_off(user) = User.where(id: user.id).update_all(switched_off_at: now)
  def switched_on(user) = User.where(id: user.id).update_all(switched_off_at: nil)

  # --- lesson, credit and package, then the coach; the coach, then package -----------------------------

  test "a lesson of disputed credit ends as the bank's next message comes: both go through" do
    bought = buy(@ann, package(2, 16_000), renew: false)
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    says = ->(stage) { @bank.dispute_becomes("dst_1", intent_id: bought.reload.intent_id, stage: stage, status: "REQUIRES_RESPONSE", amount_cents: 16_000) }
    says.("RFI")
    Payments::Chargeback.new("dst_1", now: now).call
    travel_to t("2027-01-07 11:00")
    says.("CHARGEBACK")

    # The first is as the job settles the lesson's credit, the second as it ends the lesson, with the lesson, its credit
    # and the package in hand.
    errors = reported do
      both = stopping(Packages::Chargeback, :settle, nth: 2, at: [ :job ]) do |places|
        job = as(:job) { CardChargesJob.perform_now }
        arrived(places, :job)
        message = as(:message) { Payments::Chargeback.new("dst_1", now: now).call }
        waits_with_nothing_in_hand
        go_on(places, :job)
        ended(job, message)
      end
      assert_equal [ :done, :done ], both
    end
    assert_empty errors
    assert_equal [ "completed", [ "used" ] ], [ anns.status, anns.credit_uses.pluck(:status) ]
    assert_equal [ bought.coach_cents / 2 ], earnings.where(source: "package_credit_used").pluck(:amount_cents)
    assert_equal 0, CreditBatch.sole.left_minutes
  end

  # --- what is owed, then lesson or place; lesson or place, then what is owed ---------------------------

  # Ann's late cancellation, or her place in a class that is over, whose card says no: what charges it, and which it is.
  def cancelled_late
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 09:00")
    cancel(@ann, "2027-01-07 10:00")
    card_fails(@ann, anns.card_payments.sole)
    [ :record, -> { CardChargesJob.perform_now }, -> { anns } ]
  end

  def class_over
    group_class = group_class("2027-01-07 10:00", weekly: false)
    join(group_class, @ann, @ben)
    place = -> { GroupClassPlace.find_by!(payer: @ann) }
    travel_to t("2027-01-07 11:00")
    card_fails(@ann, place.call.card_payments.sole)
    [ :record_class, -> { GroupClasses::Settle.new(GroupClass.find(group_class.id), now: now).call }, place ]
  end

  def lesson_over
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:00")
    card_fails(@ann, anns.card_payments.sole)
    [ :record, -> { CardChargesJob.perform_now }, -> { anns } ]
  end

  # The charge that failed is about to be recorded when the account is switched off and staff pay the coach.
  %i[cancelled_late class_over lesson_over].each do |what|
    test "#{what}: it is recorded as owed as staff pay the coach for it: both go through, and staff then cover what is owed" do
      name, charging, subject = send(what)
      said = nil
      errors = reported do
        both = stopping(Payments::Unpaid, name, at: [ :job ]) do |places|
          job = as(:job, &charging)
          arrived(places, :job)
          switched_off(@ann)
          covering = as(:staff) do
            SwitchedOff.cover(subject.call, by: staff, now: now)
          rescue Admin::Refused => e
            said = e.message
          end
          waits_with_nothing_in_hand
          go_on(places, :job)
          ended(job, covering)
        end
        assert_equal [ :done, :done ], both
      end
      assert_empty errors
      # It is on the Unpaid page by then, where they press the same.
      assert_match(/isn't waiting to be charged any more/, said)
      Payments::Unpaid.cover(UnpaidCharge.sole, by: staff, now: now)
      assert_covered_once(subject.call)
    end

    test "#{what}: staff pay the coach for it as it is about to be recorded as owed: both go through, and it is owed once" do
      name, charging, subject = send(what)
      # What the job does under the coach's lock before it asks the card: a lesson's credit is settled.
      before = what == :lesson_over ? 2 : 1
      errors = reported do
        both = stopping(CoachLock, :with, nth: before, at: [ :job ]) do |job_at|
          job = as(:job, &charging)
          arrived(job_at, :job)
          switched_off(@ann)
          stopping(Payments::Unpaid, name, at: [ :staff ]) do |staff_at|
            covering = as(:staff) { SwitchedOff.cover(subject.call, by: staff, now: now) }
            arrived(staff_at, :staff)
            go_on(job_at, :job)
            waits_with_nothing_in_hand
            go_on(staff_at, :staff)
            ended(job, covering)
          end
        end
        assert_equal [ :done, :done ], both
      end
      assert_empty errors
      assert_covered_once(subject.call)
    end
  end

  # Mia earned what a charge would have brought, once, and Ann owes it once.
  def assert_covered_once(subject)
    charge = UnpaidCharge.sole
    assert_equal [ subject, true, false ], [ charge.subject, charge.covered?, charge.paid? ]
    theirs = subject.is_a?(Lesson) ? { lesson: subject } : { group_class_place: subject }
    assert_equal [ subject.fee.coach_receives_cents(charge.amount_cents) ], earnings.where(theirs).pluck(:amount_cents)
    switched_on(@ann)
    assert_books("2027-01-07 12:00")
    assert_equal 1, UnpaidCharge.count
  end

  # Twenty coaches' lessons end in the same moment. The job runs four times at once, and staff pay the coaches of the
  # payer who is switched off meanwhile.
  test "twenty coaches' lessons end at once: every one is ended once, and nobody waits for a coach while holding another" do
    @many = 20.times.map { coach("Coach #{_1}", "coach-#{_1}") }
    cat = student("Cat")
    payers = [ @ann, @ben, cat ]
    @many.each_with_index do |coach, i|
      payer = payers[i % 3]
      at = t("2027-01-06 07:00") + (i % 3).days + (i / 3).hours
      asked = Requests::Book.new(payer, coach, times: [ at ], now: now).call.lessons.sole
      Requests::AcceptBooking.new(coach, asked, now: now).call
    end
    travel_to t("2027-01-08 21:00")
    # Ann's card says no, Ben's account is switched off, and Cat pays.
    CardPayment.where(payer: @ann).each { card_fails(@ann, _1) }
    switched_off(@ben)
    bens = Lesson.where(payer: @ben).to_a
    held = Queue.new
    lock = CoachLock.method(:with)
    counting = lambda do |coach, &work|
      lock.call(coach) do
        held << ActiveRecord::Base.uncached { ActiveRecord::Base.connection.select_value("SELECT count(*) FROM pg_locks WHERE pid = pg_backend_pid() AND locktype = 'advisory' AND granted") }
        work.call
      end
    end

    errors = reported do
      go = gate
      done = CoachLock.stub(:with, counting) do
        jobs = 4.times.map { on_its_own_connection { go.pop; CardChargesJob.perform_now } }
        covering = bens.each_slice(4).map do |some|
          on_its_own_connection { go.pop; some.each { SwitchedOff.cover(Lesson.find(_1.id), by: staff, now: now) } }
        end
        (jobs + covering).tap { |all| all.size.times { go << true } }.then { ended(*_1) }
      end
      assert_equal [ :done ], done.uniq
    end
    assert_empty errors
    assert_equal [ 1 ], Array.new(held.size) { held.pop }.uniq

    assert_equal({ "completed" => 20 }, lessons.group(:status).count)
    assert_equal [ 7, 7 ], [ UnpaidCharge.where(payer: @ann, covered_at: nil).count, UnpaidCharge.where(payer: @ben).where.not(covered_at: nil).count ]
    assert_equal({ @ben.id => 7, cat.id => 6 }, earnings.joins(:lesson).group("lessons.payer_id").count)
    switched_on(@ben)
    assert_books("2027-01-08 22:00")
  end

  def coaches = @many || super

  # --- the account, then the coach; the coach, then the account ------------------------------------------

  def switch_on = Admin::AccountSwitches.on(User.find(@mia.user_id), by: staff, now: now)
  def remove = Admin::CoachRemovals.remove(mia, reason: "Moved away", by: staff, now: now)

  test "one of the staff switches a coach on as another removes them: both go through" do
    Admin::AccountSwitches.off(mia.user, reason: "Asked to", by: staff, now: now)
    both = stopping(AccountSwitch, :create!, at: [ :remove ]) do |places|
      removing = as(:remove) { remove }
      arrived(places, :remove)
      switching = as(:on) { switch_on }
      one_waits
      go_on(places, :remove)
      ended(removing, switching)
    end
    assert_equal [ :done, :done ], both
    # Switched on last, so Mia is a coach again.
    assert_equal [ nil, nil ], [ mia.removed_at, mia.user.switched_off_at ]
    assert_equal %w[removed switched_off switched_on], AccountSwitch.pluck(:action).sort
  end

  test "the coach is switched on first: removing them is refused, and nobody is paid back" do
    bought = buy(@ann, package(2, 16_000), renew: false)
    Admin::AccountSwitches.off(mia.user, reason: "Asked to", by: staff, now: now)
    said = nil
    both = stopping(AccountSwitch, :create!, at: [ :on ]) do |places|
      switching = as(:on) { switch_on }
      arrived(places, :on)
      removing = as(:remove) do
        remove
      rescue Admin::Refused => e
        said = e.message
      end
      one_waits
      go_on(places, :on)
      ended(switching, removing)
    end
    assert_equal [ :done, :done ], both
    assert_equal "Mia Seah's account was switched on again just now, so nothing is removed or paid back. Look again.", said
    assert_equal [ nil, 0, 120 ], [ mia.removed_at, bought.reload.paid_back_cents, CreditBatch.sole.left_minutes ]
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

  # --- a child's row, then their lessons and places; the coach, a place in line, then the child's row ------

  def chloe_of(*parents)
    Learner.create!(name: "Chloe Tan", birth_year: 2016).tap do |chloe|
      parents.each { GuardianLink.create!(parent: _1, learner: chloe, invited_by: (parents.first unless _1 == parents.first)) }
    end
  end

  # What a parent who takes Chloe off their list is told, or :done.
  def takes_off(parent, chloe)
    Children.remove(User.find(parent.id), Learner.find(chloe.id))
    :done
  rescue Requests::Refused => e
    e.message
  end

  # The first is stopped between seeing that Chloe can be taken off the list and doing it; the other then goes as far as
  # it gets. What each answered.
  def as_the_child_is_removed(parent, chloe, &other)
    stopping(Children, :other_parents?, nth: 2, at: [ :first ]) do |places|
      first = as(:first) { @first = takes_off(parent, chloe) }
      arrived(places, :first)
      second = as(:second) { @second = other.call }
      wait_until("the other is done, or waits") { !second.alive? || waiting_for_a_row.positive? }
      go_on(places, :first)
      assert_equal [ :done, :done ], ended(first, second)
    end
    [ @first, @second ]
  end

  def children = Learner.where(user_id: nil).map { |child| child.guardian_links.map { Copy.first_name(_1.parent.name) }.sort }

  { "their only parent" => false, "one of their two parents, who books it," => true }.each do |who, two|
    test "a lesson is being saved for a child as #{who} takes them off the list: the lesson and the child stay, and the parent is told why" do
      chloe = chloe_of(*[ @ann, (@ben if two) ].compact)
      saved, go = Queue.new, gate
      make = Lesson.method(:create!)
      # In the database, and not there for the others to see yet.
      Lesson.stub(:create!, ->(**columns) { make.call(**columns).tap { saved << true; go.pop } }) do
        booking = as(:booking) { Requests::Book.new(ann, mia, times: [ t("2027-01-07 10:00") ], learner_id: chloe.id, now: now).call }
        assert saved.pop(timeout: 15), "nothing was booked"
        removing = as(:removing) { @told = takes_off(@ann, chloe) }
        one_waits
        go << true
        assert_equal [ :done, :done ], ended(booking, removing)
      end
      assert_equal Copy.child_in_use("Chloe Tan"), @told
      assert_equal [ [ two ? %w[Ann Ben] : %w[Ann] ], "waiting_for_coach", [ 8000 ] ], [ children, anns.status, @bank.held.map(&:last) ]
    end
  end

  test "both parents take a child off their lists at once: the child goes with the second, and isn't kept with no parent" do
    chloe = chloe_of(@ann, @ben)
    assert_equal [ :done, :done ], as_the_child_is_removed(@ann, chloe) { takes_off(@ben, chloe) }
    assert_empty children
  end

  test "Ann takes a child off her list as she removes Ben from it on another phone: Ben stays, and she is told" do
    chloe = chloe_of(@ann, @ben)
    first, second = as_the_child_is_removed(@ann, chloe) do
      ParentLinks.remove(ann, Learner.find(chloe.id), @ben.id)
    rescue Requests::Refused => e
      e.message
    end
    assert_equal [ :done, Copy.not_parent("Chloe Tan") ], [ first, second ]
    assert_equal [ %w[Ben] ], children
    assert_empty Notification.where(user: @ben)
  end

  test "Ben accepts the coach's new time as Ann removes him from the child: the lesson isn't moved, and he is told why" do
    chloe = chloe_of(@ann, @ben)
    Requests::Book.new(@ann, @mia, times: [ t("2027-01-07 10:00") ], learner_id: chloe.id, now: now).call
    accept(@ann, "2027-01-07 10:00")
    move = Reschedules::Propose.new(mia, anns, starts_at: t("2027-01-07 15:00"), now: now).call
    @answers = Queue.new
    go = gate
    blocker = hold_lock_of(@mia, go)
    answering = side { Reschedules::Answer.new(RescheduleRequest.find(move.id), by: ben, accept: true, now: now, starts_at: t("2027-01-07 15:00")).call }
    wait_until("he waits for the coach's lock") { waiting_for_a_coach == 1 }
    ParentLinks.remove(ann, chloe, @ben.id)
    go << true
    assert_equal [ Copy.not_parent("Chloe Tan") ], answers(blocker, answering)
    assert_equal [ t("2027-01-07 10:00"), "waiting" ], [ anns.starts_at, move.reload.status ]
  end

  test "a parent takes a child off the list twice at once: the child is gone, and both are told so" do
    chloe = chloe_of(@ann)
    assert_equal [ :done, :done ], as_the_child_is_removed(@ann, chloe) { takes_off(@ann, chloe) }
    assert_empty children
  end

  test "a child first in line is taken off the list as a place opens: no place is given for them, and neither waits for the other" do
    chloe = chloe_of(@ann)
    cat = student("Cat")
    full = group_class("2027-01-15 10:00", weekly: false)
    full.update!(capacity: 2)
    join(full, @ben, cat)
    GroupClasses::JoinWaitingList.new(full, ann, way: "automatic", child_names: [ "Chloe Tan" ], child_birth_years: [ 2016 ], now: now).call
    GroupClasses::Leave.new(full, cat, learner_id: own(cat).id, scope: "this_class", now: now).call
    first, given = as_the_child_is_removed(@ann, chloe) { GroupClasses::GivePlaces.new(GroupClass.find(full.id), now: now).call }
    assert_equal [ :done, 0 ], [ first, given ]
    assert_equal [ [], [ @ben ] ], [ children, full.places.confirmed.map(&:payer) ]
    assert_empty Notification.where(user: @ann)
  end

  test "a holiday is set for a child as they are taken off the list: it isn't set, and the child isn't found" do
    chloe = chloe_of(@ann)
    set = StudentHolidays::Set.new(ann, learners: [ Learner.find(chloe.id) ], starts_on: Date.new(2027, 1, 7), ends_on: Date.new(2027, 1, 8), now: now)
    first, second = as_the_child_is_removed(@ann, chloe) do
      set.call
    rescue ActiveRecord::RecordNotFound => e
      e.model
    end
    assert_equal [ :done, "Learner" ], [ first, second ]
    assert_empty StudentHoliday.all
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
