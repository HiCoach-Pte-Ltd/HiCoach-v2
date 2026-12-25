require "support/own_connections"
require "support/books"

# For tests of two things at the same moment: Mia the coach, Ann and Ben her students, and staff, in a database with
# nothing else, and ways to stop each side where it matters.
module AtOnce
  extend ActiveSupport::Concern
  include OwnConnections
  include Books

  included do
    self.use_transactional_tests = false

    setup do
      empty_the_database(but: [ Sport, Fee, RenewalSwitch ])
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
    rescue Requests::Refused, Admin::Refused, Family::NotTheirs => e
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
  # before it waits for that payment. asking: :capture is to take money that is held.
  def as_the_card_is_held(first, second, asking: :confirm_hold)
    @answers = Queue.new
    arrived, go = Queue.new, gate
    @bank.singleton_class.define_method(asking) do |*args, **options|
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
end
