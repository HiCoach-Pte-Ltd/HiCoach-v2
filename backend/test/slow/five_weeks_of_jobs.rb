require "test_helper"
require "fugit"
require "support/books"

# Five weeks in the life of a busy coach, with every job in config/recurring.yml running as the clock moves. At
# the end of each week the sums are checked: money in, earnings, wallet, payouts, credit, notices, and nothing
# left behind.
#
# It takes about 5 minutes, so its name doesn't end in _test and the normal run leaves it out. Run it by hand:
#
#   bin/rails test test/slow/five_weeks_of_jobs.rb
#   STEP=15 bin/rails test test/slow/five_weeks_of_jobs.rb    # the clock moves 15 minutes at a time, not 30
#   TELL=1 bin/rails test test/slow/five_weeks_of_jobs.rb     # prints what each person is told
#
# The three tasks that need the job runner's own tables, which the test database doesn't have, are left out
# (LostJobsTest has two of them). The jobs that run at 3 am run once a day; the others run at every step. A job added to config/recurring.yml runs
# here too. With STEP=1 the clock stops at every minute and each job runs at its own, as the real clock has it
# (about an hour).
class FiveWeeksOfJobs < ActiveSupport::TestCase
  include Books

  # Airwallex with its own list of what moved, which BooksJob compares with HiCoach's records every morning. A line is
  # written when the money moves, also when the answer is lost on the way.
  class ListedBank < Bank
    attr_reader :lines

    def initialize = (super; @lines = [])

    def transactions(from:)
      check!
      lines.select { _1.at >= from }
    end

    # 3.3% + S$0.50 is what Airwallex keeps of a card payment (docs/requirements.md, "Money").
    def capture(intent_id, cents) = listing(@captured, "PAYMENT", cents, fee: (cents * BigDecimal("0.033")).round + 50) { super }
    def create_refund(intent_id, amount_cents:, request_id:) = listing(@refunds, "REFUND", -amount_cents) { super }
    def send_payout(recipient_id:, amount_cents:, request_id:, reference:) = listing(@payouts, "PAYOUT", -amount_cents) { super }

    def settle_transfers
      sent = @payouts.select { |_, payout| payout[:state] == "SCHEDULED" }
      super
      sent.each { |id, payout| line(id, "PAYOUT_FAILURE", payout[:amount_cents]) if payout[:state] == "FAILED" }
    end

    private

    # made: where the stand-in keeps what it did, by its id. Nothing new there means that no money moved.
    def listing(made, type, cents, fee: 0)
      before = made.size
      yield
    ensure
      line(made.to_a.last.first, type, cents, fee: fee) if made.size > before
    end

    def line(id, type, cents, fee: 0)
      @lines << Payments::Transaction.new(source_id: id, type: type, amount_cents: cents, fee_cents: fee, currency: Payments::CURRENCY, at: Time.current)
    end
  end

  STEP = ENV.fetch("STEP", "30").to_i.minutes
  STARTS = "2027-01-04 06:00" # a Monday
  ENDS = "2027-02-08 06:00"
  # What staff are told on Sun 10 Jan, when Airwallex is down from 12:00 to 18:00.
  DOWN_TOLD = /\A2027-01-10 1[2-7]:.* Payments::OutOfReach: down/

  setup do
    travel_to t(STARTS)
    # Only the people made here: the sample people have no cards and their lessons no money.
    Lesson.where(status: %w[confirmed waiting_for_coach waiting_for_student]).update_all(status: "declined")
    RecurringSeries.update_all(status: "cancelled")
    CoachEarning.delete_all
    Notification.delete_all
    @queue_was = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = @queue = ClockQueue.new
    Payments.gateway = @bank = ListedBank.new
    Rails.error.subscribe(@errors = Errors.new)
    @wrong = []
    @tennis = sports(:tennis)
    @staff = User.create!(email: "ops@hicoach.app", name: "Ops")
    StaffMember.create!(email: @staff.email, user: @staff, approves_payouts: true)
    @mia = coach("Mia Seah", "mia-seah")
    @ned = coach("Ned Ong", "ned-ong")
  end

  teardown do
    Rails.error.unsubscribe(@errors)
    Payments.gateway = nil
    ActiveJob::Base.queue_adapter = @queue_was
  end

  test "five weeks go by and the sums are right at the end of each" do
    plan = plans
    clock = t(STARTS)
    while clock <= t(ENDS)
      travel_to clock
      plan.delete(clock)&.each { |what, act| puts "#{clock.strftime('%a %-d %b %H:%M')} #{what}" if ENV["TELL"]; act.call }
      run_jobs(clock)
      tell if ENV["TELL"]
      check if clock.sunday? && clock.hour == 23 && clock.min.zero?
      clock += STEP
    end
    assert_empty plan.keys, "planned for a time the clock never stopped at"
    check
    # What the story is there to show: that each of these happened, and wasn't skipped.
    assert_equal "failed_hold", lesson(@dan, "2027-01-14 10:00").cancellation.reason
    assert_equal "charged", lesson(@dan, "2027-01-28 11:00").card_payments.sole.status
    assert_equal 1, @may_package.coach_earnings.where(source: "package_credit_expired").count
    assert_equal 0, Coach::Wallet.new(@ned, now: Time.current).call.values_at(:available_cents, :pending_cents).sum
    assert_empty @ned.withdrawals.where.not(status: "paid")
    assert_equal "charged", lesson(@cat, "2027-02-03 10:00").card_payments.sole.status
    assert_empty @wrong, @wrong.map { |day, what| "#{day}: #{what}" }.join("\n")
    assert_equal 1, @errors.all.grep(DOWN_TOLD).size, "staff are told once that Airwallex is down"
    one_cent_is_found
  end

  private

  # The mornings above were quiet because everything was equal, not because nothing was compared: with one cent more on
  # Airwallex's line for Cat's lesson, the same days are told, and only that.
  def one_cent_is_found
    paid = lesson(@cat, "2027-02-03 10:00").card_payments.sole
    @bank.lines.map! { _1.source_id == paid.intent_id ? _1.with(amount_cents: _1.amount_cents + 1) : _1 }
    JobRun.find_by!(name: BooksJob::DAYS).update!(finished_at: t("2027-02-01 00:00"))
    told = assert_error_reported(BooksJob::Differ) { BooksJob.perform_now }.error.message
    sgd = ->(cents) { format("S$%.2f", cents / 100.0) }
    assert_equal "A card or PayNow payment is #{sgd.(paid.charged_cents)} in HiCoach and #{sgd.(paid.charged_cents + 1)} at Airwallex (#{paid.intent_id})", told.split(": ", 2).last
  end

  # --- the clock ---------------------------------------------------------------------------------

  def tasks
    @tasks ||= YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production").except("clear_solid_queue_finished_jobs", "clear_failed_jobs", "lost_jobs").values
  end

  def run_jobs(clock)
    @queue.run_due
    @bank.settle_transfers
    tasks.each do |task|
      next unless STEP == 1.minute ? Fugit.parse(task["schedule"]).match?(clock) : !daily?(task) || (clock.hour == 3 && clock.min.zero?)

      task["class"] ? task["class"].constantize.perform_now : eval(task["command"]) # rubocop:disable Security/Eval -- our own file
    end
  end

  def daily?(task) = Fugit.parse(task["schedule"]).rough_frequency >= 1.day.to_i

  def dispute(stage, status)
    bought = PackagePurchase.paid.find_by!(payer: @eve)
    @bank.dispute_becomes("dst_eve", intent_id: bought.intent_id, stage: stage, status: status, amount_cents: bought.charged_cents)
    Payments::Chargeback.new("dst_eve", now: Time.current).call
  end

  def close(user)
    closing = Identity::CloseAccount.new(user)
    assert closing.clear?, "#{user.name} can't close: #{closing.call[:outstanding]}"
    closing.close!(Identity::CloseAccount::WORD)
  end

  def withdraw(coach)
    Coach::Withdraw.new(coach, now: Time.current).call if Coach::Wallet.available_cents(coach, Time.current).positive?
  end

  def approve_payouts = (Payouts::Approve.new(staff: @staff, now: Time.current).call if Payouts::List.new(now: Time.current).ready.any?)

  # --- what happens ----------------------------------------------------------------------------------

  def plans
    plan = Hash.new { |all, at| all[at] = [] }
    at = ->(time, what, &act) { plan[t(time)] << [ what, act ] }

    at.("2027-01-04 06:00", "everyone books") do
      @ann, @ben, @cat, @dan, @eve, @fay, @gil, @hal, @ivy, @kim, @lou, @may = %w[Ann Ben Cat Dan Eve Fay Gil Hal Ivy Kim Lou May].map { student(_1) }
      @ola = student("Ola", coach: @ned)
      weekly_asked(@ann, "2027-01-11 10:00")
      buy(@ben, package(5, 40_000), renew: true)
      weekly(@ben, "2027-01-05 10:00", hours: 2)
      buy(@cat, package(3, 24_000), renew: false)
      weekly(@cat, "2027-01-06 10:00")
      weekly_asked(@dan, "2027-01-07 10:00")
      buy(@eve, package(6, 48_000, payout: "upfront"), renew: false)
      weekly_asked(@eve, "2027-01-08 10:00")
      @weekly_class = group_class("2027-01-09 09:00", weekly: true)
      join(@weekly_class, @gil, @hal, @ivy)
      weekly_asked(@ola, "2027-01-05 15:00", coach: @ned)
      # Four weeks is the shortest a package's credit can last: this one runs out on 1 Feb with an hour unused.
      @may_package = buy(@may, package(2, 16_000, weeks: 4), renew: false)
    end
    at.("2027-01-05 09:00", "Fay and Kim ask for lessons, and Lou for one nobody answers; May for one hour of hers") do
      ask(@fay, "2027-01-07 14:00")
      ask(@fay, "2027-01-13 14:00")
      @bank.asks_first << @kim.airwallex_customer_id
      ask(@kim, "2027-01-08 14:00")
      ask(@lou, "2027-01-08 16:00")
      ask(@may, "2027-01-09 14:00")
    end
    at.("2027-01-05 12:00", "Mia accepts Fay's, Kim's and May's") do
      accept(@fay, "2027-01-07 14:00")
      accept(@fay, "2027-01-13 14:00")
      accept(@kim, "2027-01-08 14:00")
      accept(@may, "2027-01-09 14:00")
    end
    at.("2027-01-05 20:00", "Kim's bank approves") do
      approval = Payments::Approval.new(lesson(@kim, "2027-01-08 14:00"), @kim, now: Time.current)
      intent = approval.start[:intent_id]
      @bank.approve(intent)
      approval.finish(intent)
    end
    at.("2027-01-07 08:00", "Fay cancels late") { cancel(@fay, "2027-01-07 14:00") }
    at.("2027-01-07 15:00", "Mia gives half of it back") { Waivers::Set.new(@mia, lesson(@fay, "2027-01-07 14:00"), minutes: 30, now: Time.current).call }
    at.("2027-01-07 20:00", "Dan's card stops working, before the hold for next week") { @bank.declines << @dan.airwallex_customer_id }
    at.("2027-01-10 12:00", "Airwallex is down for 6 hours") { @bank.down = true }
    at.("2027-01-10 18:00", "Airwallex is back") { @bank.down = false }
    at.("2027-01-11 10:30", "rain stops Ann's lesson half way") { Weather::Report.new(@mia, lesson(@ann, "2027-01-11 10:00"), stopped_at: Time.current, now: Time.current).call }
    at.("2027-01-12 09:00", "a class nobody but Hal joins") { join(group_class("2027-01-15 18:00", weekly: false), @hal) }
    at.("2027-01-13 09:00", "Eve disputes the package: her bank takes the money") { dispute("CHARGEBACK", "REQUIRES_RESPONSE") }
    at.("2027-01-14 09:00", "Dan adds a card that works") do
      PaymentCard.where(user: @dan).update_all(status: "replaced")
      @bank.declines.clear
      give_card(@dan)
    end
    at.("2027-01-16 07:00", "Ivy leaves this week's class late") { GroupClasses::Leave.new(week_of("2027-01-16"), @ivy, learner_id: own(@ivy).id, scope: "this_class", now: Time.current).call }
    at.("2027-01-17 12:00", "Mia sets a holiday, Mon 25 to Wed 27 Jan") { Holidays::Set.new(@mia, starts_on: Date.new(2027, 1, 25), ends_on: Date.new(2027, 1, 27), now: Time.current).call }
    at.("2027-01-18 13:00", "Ann disagrees about her lesson") { Disagreements::Write.new(lesson(@ann, "2027-01-18 10:00"), user: @ann, side: "student", text: "It was half an hour.", now: Time.current).call }
    at.("2027-01-20 09:00", "HiCoach decides for Ann") do
      Disagreements::Decide.new(lesson(@ann, "2027-01-18 10:00").disagreement, choice: "refunded-60", decision: "It was.", by: @staff, now: Time.current).call
    end
    at.("2027-01-21 12:00", "Dan moves this lesson and all later ones to 11 am") do
      asked = Reschedules::Ask.new(@dan, lesson(@dan, "2027-01-28 10:00"), times: [ t("2027-01-28 11:00") ], scope: "all_later", now: Time.current).call
      Reschedules::Answer.new(asked, by: @mia.user, accept: true, now: Time.current, starts_at: t("2027-01-28 11:00")).call
    end
    at.("2027-01-20 11:00", "Ola ends the weekly lesson with Ned") { cancel(@ola, "2027-01-26 15:00", scope: "all_later") }
    at.("2027-01-21 17:00", "Ned closes the account, an hour after the last money stops pending") do
      close(@ned.user)
    end
    at.("2027-01-28 09:00", "Eve's bank drops the dispute") { dispute("CHARGEBACK", "WON") }
    at.("2027-01-28 11:30", "Airwallex takes Dan's money and its answers are lost") { @bank.lose_answer = true }
    at.("2027-01-28 13:00", "its answers arrive again") { @bank.lose_answer = false }
    at.("2027-01-31 09:30", "and are lost as the payouts are sent") { @bank.lose_answer = true }
    at.("2027-01-31 11:00", "and arrive again") { @bank.lose_answer = false }
    at.("2027-01-29 09:00", "Fay closes the account") { close(@fay) }
    at.("2027-02-01 12:00", "Hal leaves the weekly class for good") { GroupClasses::Leave.new(week_of("2027-02-06"), @hal, learner_id: own(@hal).id, scope: "every_week", now: Time.current).call }

    (0..4).each do |week|
      friday = t("2027-01-08 18:00") + week.weeks
      plan[friday] << [ "the coaches withdraw", -> { [ @mia, @ned ].each { withdraw(_1) unless Identity::Access.refused?(_1.user) } } ]
      plan[friday + 40.hours] << [ "staff send the payouts", -> { approve_payouts } ]
    end
    at.("2027-01-17 09:00", "the coaches' bank turns transfers away") { @bank.turned_away = true }
    at.("2027-01-18 09:00", "it takes them again, and staff send them again") do
      @bank.turned_away = false
      Withdrawal.where(status: "failed").each { Payouts::Approve.new(staff: @staff, now: Time.current, only: _1).call }
    end
    plan.default = nil
    plan
  end

  def week_of(date) = @weekly_class.group_class_series.group_classes.find_by!(starts_at: t("#{date} 09:00"))

  # --- the sums ----------------------------------------------------------------------------------------

  def check
    now = Time.current
    # MoneyWatchJob rightly reports the hours Airwallex is down for.
    wrong = [ *@errors.all.grep_v(Regexp.union(/Payments::Unavailable: down/, DOWN_TOLD)).map { "an error was reported: #{_1}" }, *wrong_money, *wrong_lessons(now), *wrong_credit, *wrong_wallets(now), *wrong_notices, *stuck(now) ]
    @wrong += (wrong - @wrong.map(&:last)).map { [ now.in_time_zone.strftime("%a %-d %b"), _1 ] }
  end

  def tell
    @told ||= {}
    Notification.where.not(id: @told.keys).order(:created_at).includes(:user).each do |notice|
      @told[notice.id] = true
      puts "    #{notice.user.name}: #{notice.kind} | #{Push::Words.new(notice).message&.then { [ _1.title, _1.body ].join(' | ') }}"
    end
  end
end
