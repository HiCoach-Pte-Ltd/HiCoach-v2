require "test_helper"
require "support/own_connections"
require "support/books"

# Two things at the same moment that touch one lesson, one place, one hour of credit or one coach's money. Both have
# read what there is and wait for the coach's lock (or one of them for Airwallex) when the other goes ahead, so the
# second acts on what is no longer so unless it looks again. Whichever goes first, one of them wins, the other is
# refused or does nothing, and the sums are right (Books).
#
# Every pair, at every place they can meet: test/slow/at_the_same_moment.rb. Those with a test of their own beside
# their service (*_locks_test.rb, coach/money_at_once_test.rb) aren't here.
class AtTheSameMomentTest < ActiveSupport::TestCase
  include OwnConnections
  include Books

  self.use_transactional_tests = false

  setup do
    empty_the_database(but: [ Sport, Fee ])
    travel_to t("2027-01-05 09:00")
    Payments.gateway = @bank = Bank.new
    @tennis = Sport.find_by!(name: "Tennis")
    @mia, @ned = coach("Mia Seah", "mia-seah"), coach("Ned Ong", "ned-ong")
    @ann, @ben = student("Ann"), student("Ben")
    @staff = User.create!(email: "ops@hicoach.app", name: "Ops")
    StaffMember.create!(email: @staff.email, user: @staff, approves_payouts: true)
  end

  teardown do
    finish_threads
    Payments.gateway = nil
    # The next test loads the sample people afresh.
    empty_the_database
  end

  def now = Time.current
  def ann = User.find(@ann.id)
  def ben = User.find(@ben.id)
  def mia = CoachProfile.find(@mia.id)
  def staff = User.find(@staff.id)
  def anns = Lesson.find_by!(payer: @ann)
  def bens = Lesson.find_by!(payer: @ben)

  # What each side answered: :done, or the sentence it was refused with. Any other error fails the test.
  def side
    on_its_own_connection do
      yield
      @answers << :done
    rescue Requests::Refused, Admin::Refused => e
      @answers << e.message
    end
  end

  # All of them wait for Mia's lock before any goes ahead: the first given gets it first, and the others then act on
  # what they read before it did.
  def at_once(*acts)
    @answers = Queue.new
    go = gate
    blocker = hold_lock_of(@mia, go)
    sides = acts.each_with_index.map do |act, i|
      side(&act).tap { wait_until("it waits for the lock") { waiting_for_a_coach == i + 1 } }
    end
    go << true
    answers(blocker, *sides)
  end

  # The first is about to ask Airwallex to hold the money when the second happens: all of it, or as far as it gets
  # before it waits for that payment.
  def as_the_card_is_held(first, second)
    @answers = Queue.new
    arrived, go = Queue.new, gate
    @bank.singleton_class.define_method(:confirm_hold) do |*args, **options|
      if Thread.current[:held_up]
        arrived << true
        go.pop
      end
      super(*args, **options)
    end
    holding = side do
      Thread.current[:held_up] = true
      first.call
    end
    assert arrived.pop(timeout: 5), "the card was never asked"
    other = side(&second)
    wait_until("the other is done, or waits") { !other.alive? || waiting_for_a_row.positive? }
    go << true
    answers(holding, other)
  end

  def waiting_for_a_row
    ActiveRecord::Base.connection.select_value("SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
  end

  def answers(*sides)
    assert sides.all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal [ :done ] * sides.size, sides.map(&:value)
    # What they wrote is read afresh: this thread answers a question it asked before from its cache.
    ActiveRecord::Base.connection.clear_query_cache
    @answers.size.times.map { @answers.pop }
  end

  # The jobs run now and once it is all over; then every sum is right.
  def assert_books(over)
    [ now + 5.minutes, t(over), t(over) + 65.minutes ].each do |clock|
      travel_to clock
      @bank.settle_transfers
      [ LapseRequestsJob, ClassPaymentsJob, CardChargesJob, CardHoldsJob, PayoutsJob, CardRefundsJob, PackageCreditsJob ].each(&:perform_now)
    end
    assert_empty wrong_money + wrong_lessons(now) + wrong_credit + wrong_wallets(now) + wrong_notices + stuck(now)
  end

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
    assert_equal [ :done, Copy.refusal("not_waiting"), :done ], answers
    assert_equal [ "cancelled", [ "request_withdrawn" ] ], [ anns.status, Cancellation.pluck(:reason) ]
    assert_books("2027-01-07 12:00")
    assert_empty @bank.captured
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

  # The first is about to tell someone when the second comes to tell them too.
  def as_the_notice_is_written(act)
    @answers = Queue.new
    arrived, go = Queue.new, gate
    record = Notify.method(:record)
    waiting = lambda do |**notice|
      if Thread.current[:held_up]
        Thread.current[:held_up] = false
        arrived << true
        go.pop
      end
      record.call(**notice)
    end
    Notify.stub(:record, waiting) do
      first = side do
        Thread.current[:held_up] = true
        act.call
      end
      assert arrived.pop(timeout: 5), "nobody was told"
      second = side(&act)
      wait_until("the other is done, or waits") { !second.alive? || waiting_for_a_row.positive? }
      go << true
      answers(first, second)
    end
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
    # She doesn't, so a day before they start she loses both. Ben's place stays.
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

  def class_of_two(start = "2027-01-07 10:00")
    params = { starts_at: t(start).iso8601, duration_minutes: 60, repeats: false, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    GroupClasses::Create.new(@mia, ActionController::Parameters.new(params), now: now).call
  end

  def joins(group_class, user) = -> { GroupClasses::Join.new(GroupClass.find(group_class.id), User.find(user.id), now: now, myself: true).call }

  test "two students join for the last place at once: one is in, and the other's hold is let go" do
    group_class = class_of_two
    joins(group_class, student("Cat")).call
    assert_equal [ :done, Copy.refusal("class_full") ].map(&:to_s), at_once(joins(group_class, @ann), joins(group_class, @ben)).map(&:to_s).sort_by { _1 == "done" ? 0 : 1 }
    assert_equal [ 2, 2 ], [ group_class.reload.joined, @bank.held.size ]
    assert_books("2027-01-07 12:00")
    assert_equal 2, @bank.captured.size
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
    assert_equal [ :done, Copy.refusal("not_cancellable"), Copy.refusal("not_waiting") ].sort_by(&:to_s), answers.sort_by(&:to_s)
    assert_equal [ "cancelled", t("2027-01-07 10:00"), 1 ], [ anns.status, anns.starts_at, Cancellation.count ]
    assert_not_includes %w[waiting accepted], move.reload.status
    assert_books("2027-01-07 17:00")
    assert_empty @bank.captured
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
end
