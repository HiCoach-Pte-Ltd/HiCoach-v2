require "test_helper"
require "fugit"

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
# The jobs that run at 3 am run once a day; the others run at every step. A job added to config/recurring.yml runs
# here too. shortcut: not at their own minutes, because every minute of five weeks takes hours.
class FiveWeeksOfJobs < ActiveSupport::TestCase
  STEP = ENV.fetch("STEP", "30").to_i.minutes
  STARTS = "2027-01-04 06:00" # a Monday
  ENDS = "2027-02-08 06:00"

  # Airwallex, with cards that behave each in their own way.
  class Bank < Payments::Fake
    # declines, asks_first: the customers whose card is declined, or whose bank wants to approve the payment.
    # turned_away: while set, the coaches' bank turns every transfer away.
    attr_reader :declines, :asks_first
    attr_accessor :turned_away

    def initialize
      super
      @declines = []
      @asks_first = []
    end

    def confirm_hold(intent_id, customer_id:, consent_id:)
      self.decline_with = ("insufficient_funds" if declines.include?(customer_id))
      self.needs_action = asks_first.include?(customer_id)
      super
    end

    # What Airwallex would have done by itself since: transfers and refunds arrive.
    def settle_transfers
      @payouts.each_value { _1.merge!(turned_away ? { state: "FAILED", failure_reason: "account closed" } : { state: "PAID" }) if _1[:state] == "SCHEDULED" }
      @refunds.each_value { _1[:state] = "SETTLED" if _1[:state] == "RECEIVED" }
    end
  end

  # Runs a job as soon as it is asked for, and one asked for later when the clock gets there.
  class ClockQueue
    def initialize = @later = []
    def enqueue(job) = ActiveJob::Base.execute(job.serialize)
    def enqueue_at(job, at) = @later << [ at, job.serialize ]
    def enqueue_after_transaction_commit? = false
    def stopping? = false

    def run_due
      due, @later = @later.partition { |at, _| at <= Time.current.to_f }
      due.each { |_, job| ActiveJob::Base.execute(job) }
    end
  end

  # Every error the app reports to its error tracker.
  class Errors
    attr_reader :all

    def initialize = @all = []
    def report(error, handled:, severity:, context:, source: nil) = @all << "#{Time.current.in_time_zone} #{error.class}: #{error.message} #{context.except(:job)}"
  end

  setup do
    travel_to t(STARTS)
    # Only the people made here: the sample people have no cards and their lessons no money.
    Lesson.where(status: %w[confirmed waiting_for_coach waiting_for_student]).update_all(status: "declined")
    RecurringSeries.update_all(status: "cancelled")
    CoachEarning.delete_all
    Notification.delete_all
    @queue_was = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = @queue = ClockQueue.new
    Payments.gateway = @bank = Bank.new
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
  end

  private

  # --- the clock ---------------------------------------------------------------------------------

  def tasks
    @tasks ||= YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production").except("clear_solid_queue_finished_jobs").values
  end

  def run_jobs(clock)
    @queue.run_due
    @bank.settle_transfers
    tasks.each do |task|
      next if daily?(task) && !(clock.hour == 3 && clock.min.zero?)

      task["class"] ? task["class"].constantize.perform_now : eval(task["command"]) # rubocop:disable Security/Eval -- our own file
    end
  end

  def daily?(task) = Fugit.parse(task["schedule"]).rough_frequency >= 1.day.to_i

  # --- the people ----------------------------------------------------------------------------------

  def coach(name, slug)
    user = User.create!(email: "#{slug}@example.sg", name: name, roles: %w[coach])
    CoachProfile.create!(user: user, slug: slug).tap do |made|
      CoachSport.create!(coach_profile: made, sport: @tennis, hourly_rate_cents: 8000)
      (1..7).each { WeeklyAvailability.create!(coach_profile: made, weekday: _1, start_minute: 7 * 60, end_minute: 21 * 60) }
      Coach::SaveBankAccount.new(made, bank: "dbs", account_number: "0012345678", account_name: name, now: Time.current).call
    end
  end

  def student(name, coach: @mia, card: true)
    user = User.create!(email: "#{name.downcase}@example.sg", name: "#{name} Tan", roles: %w[student])
    learner = Learner.create!(name: user.name, user: user)
    CoachStudent.create!(coach_profile: coach, payer: user, learner: learner, joined_on: Date.current)
    give_card(user) if card
    user
  end

  def own(user) = Learner.find_by!(user: user)

  # The coach books it for a student with credit.
  def weekly(user, start, hours: 1, coach: @mia)
    params = { student: { learner_id: own(user).id, payer_id: user.id }, starts_at: t(start).iso8601, duration_minutes: hours * 60, repeats: true,
               place_chosen_by: "coach", location_name: "Kallang Tennis Centre", court_booker: "coach" }
    Lessons::BookConfirmed.new(coach, ActionController::Parameters.new(params), now: Time.current).call
  end

  # The student asks for it on the booking page and the coach accepts.
  def weekly_asked(user, start, hours: 1, coach: @mia)
    series = Requests::Book.new(user, coach, times: [ t(start) ], length: hours * 60, repeat: true, now: Time.current).call.series.sole
    Requests::AcceptSeries.new(coach, series, now: Time.current).call
  end

  def package(hours, price, payout: "per_lesson", weeks: 52)
    Package.create!(coach_profile: @mia, sport: @tennis, hours: hours, price_cents: price, payout: payout, expiry_weeks: weeks)
  end

  def buy(user, package, renew:)
    Packages::Buy.new(PackageLink.create!(coach_profile: @mia, package: package), user, now: Time.current, auto_renew: renew).call
  end

  def ask(user, start) = Requests::Book.new(user, @mia, times: [ t(start) ], now: Time.current).call.lessons.sole
  def accept(user, start) = Requests::AcceptBooking.new(@mia, lesson(user, start), now: Time.current).call
  def lesson(user, start) = Lesson.where(status: %w[confirmed waiting_for_coach completed cancelled]).find_by!(payer: user, starts_at: t(start))
  def cancel(user, start, scope: "this_lesson") = Lessons::CancelByStudent.new(user, lesson(user, start), scope: scope, now: Time.current).call

  def group_class(start, weekly:)
    params = { starts_at: t(start).iso8601, duration_minutes: 60, repeats: weekly, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 2, rates: [ 6000, 5000, 5500 ].each_with_index.map { |cents, i| { students: i + 2, hourly_rate_cents: cents } } }
    GroupClasses::Create.new(@mia, ActionController::Parameters.new(params), now: Time.current).call
  end

  def join(group_class, *users) = users.each { GroupClasses::Join.new(group_class, _1, now: Time.current, myself: true).call }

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
    wrong = [ *@errors.all.map { "an error was reported: #{_1}" }, *wrong_money, *wrong_lessons(now), *wrong_credit, *wrong_wallets(now), *wrong_notices, *stuck(now) ]
    @wrong += (wrong - @wrong.map(&:last)).map { [ now.in_time_zone.strftime("%a %-d %b"), _1 ] }
  end

  def coaches = [ @mia, @ned ]
  def earnings = CoachEarning.where(coach_profile: coaches)
  def lessons = Lesson.where(coach_profile: coaches)
  def places = GroupClassPlace.where(group_class: GroupClass.where(coach_profile: coaches))
  def title(thing) = thing.is_a?(Lesson) ? "#{thing.payer&.name}'s lesson of #{thing.starts_at.in_time_zone.strftime('%-d %b %H:%M')}" : "#{thing.payer.name}'s place on #{thing.group_class.starts_at.in_time_zone.strftime('%-d %b')}"

  # Every cent Airwallex took is a payment HiCoach recorded, and every payment has the coach's one earning.
  def wrong_money
    taken = @bank.captured.sum(&:last)
    recorded = CardPayment.where(status: "charged").sum(:charged_cents) + PackagePurchase.paid.sum(:charged_cents)
    wrong = []
    wrong << "Airwallex took #{taken}, HiCoach recorded #{recorded}" if taken != recorded
    { lesson_id: [ lessons, %w[lesson_charge cancellation_charge] ], group_class_place_id: [ places, %w[class_charge] ] }.each do |key, (things, sources)|
      things.includes(:card_payments, :unpaid_charge).find_each do |thing|
        charged = thing.card_payments.select { _1.status == "charged" }
        earned = CoachEarning.where(key => thing.id, source: sources)
        wrong << "#{title(thing)} was charged #{charged.size} times" if charged.size > 1
        wrong << "#{title(thing)} has #{charged.size} charges and #{earned.size} earnings" if charged.size != earned.size
        next if charged.empty? || earned.empty?

        coachs = thing.fee.coach_receives_cents(charged.first.charged_cents)
        wrong << "#{title(thing)}: S$#{charged.first.charged_cents / 100.0} charged, #{earned.first.amount_cents} earned, not #{coachs}" if earned.first.amount_cents != coachs
      end
    end
    PackagePurchase.paid.where(coach_profile: coaches).find_each do |bought|
      got = bought.coach_earnings.where(source: %w[package_upfront package_credit_used package_credit_expired]).sum(:amount_cents)
      wrong << "#{bought.payer.name}'s package paid the coach #{got} of #{bought.coach_cents}, recorded #{bought.paid_out_cents}" if got != bought.paid_out_cents || got > bought.coach_cents
      wrong << "#{bought.payer.name}'s package is finished and #{bought.coach_cents - got - bought.paid_back_cents} was never paid" if bought.settled? && !bought.upfront? && got + bought.paid_back_cents != bought.coach_cents
    end
    wrong
  end

  # A lesson that went ahead is paid for once: by credit, by card, or owed. One that didn't costs nothing.
  def wrong_lessons(now)
    lessons.where(ends_at: ..now - 1.hour).includes(:cancellation, :unpaid_charge, :credit_uses, :card_payments).flat_map do |lesson|
      credit = lesson.credit_uses.select { _1.status == "used" }.sum(&:minutes)
      card = lesson.card_payments.select { _1.status == "charged" }.sum(&:charged_cents)
      owed = lesson.unpaid_charge && !lesson.unpaid_charge.paid? ? lesson.unpaid_charge.amount_cents : 0
      free = %w[declined expired].include?(lesson.status) || (lesson.status == "cancelled" && !lesson.cancellation.charged?)
      due = free ? 0 : Lesson.price_cents_for(lesson.rate_cents, lesson.duration_minutes - credit)
      wrong = []
      wrong << "#{title(lesson)} is #{lesson.status}, and it is over" unless %w[completed cancelled declined expired].include?(lesson.status)
      wrong << "#{title(lesson)} (#{lesson.status}, #{credit} min of credit) should cost the card #{due}: #{card} charged, #{owed} owed" if card + owed != due
      wrong << "#{title(lesson)} was free and used credit" if free && credit.positive?
      wrong
    end
  end

  def wrong_credit
    CreditBatch.where(coach_profile: coaches).includes(:credit_uses, :payer).flat_map do |batch|
      raw = batch.minutes - batch.taken_minutes
      wrong = []
      wrong << "#{batch.payer.name}'s #{batch.source} credit: #{-raw} minutes more were used than given" if raw.negative?
      batch.credit_uses.each do |use|
        ended = %w[completed cancelled declined expired].include?(use.lesson.status)
        wrong << "#{title(use.lesson)} is over and still reserves credit" if use.reserved? && ended
      end
      wrong
    end + lessons.where(status: "confirmed").select { |l| l.reserved_credit_minutes != l.credit_uses.reject(&:returned?).sum(&:minutes) }
                 .map { "#{title(_1)} says it reserves #{_1.reserved_credit_minutes} minutes and its credit says otherwise" }
  end

  def wrong_wallets(now)
    coaches.flat_map do |coach|
      wallet = Coach::Wallet.new(coach, now: now).call
      earned = earnings.where(coach_profile: coach).sum(:amount_cents)
      asked = coach.withdrawals.sum(:amount_cents)
      paid = coach.withdrawals.where(status: "paid").sum(:amount_cents)
      sent = Payout.where(withdrawal: coach.withdrawals, status: "paid").sum(:amount_cents)
      wrong = []
      wrong << "#{coach.user.name}: #{wallet[:available_cents]} available + #{wallet[:pending_cents]} pending + #{asked} withdrawn is not the #{earned} earned" if wallet[:available_cents] + wallet[:pending_cents] + asked != earned
      wrong << "#{coach.user.name}: #{paid} said to be paid, #{sent} sent" if paid != sent
      wrong + coach.withdrawals.select { _1.payouts.count { |p| p.status != "failed" } > 1 }.map { "#{coach.user.name}: a withdrawal was sent twice" }
    end + (back = @bank.refunds.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }
           back == CardRefund.where(status: %w[sent done]).sum(:amount_cents) ? [] : [ "Airwallex sent #{back} back to cards, and HiCoach recorded something else" ]) +
      (at_bank = @bank.payouts.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }
           ours = Payout.where.not(status: %w[failed starting]).sum(:amount_cents)
           at_bank == ours ? [] : [ "Airwallex sent #{at_bank}, HiCoach recorded #{ours}" ])
  end

  # The same words, about the same thing, twice.
  def wrong_notices
    # A package bought again, or a payout of the same amount, has the same words: one notice for each.
    bought = PackagePurchase.paid.where(coach_profile: coaches)
    wrong = { "package_bought" => bought.count, "package_renewed" => bought.where.not(renewed_from_id: nil).count,
              "payout_paid" => Payout.where(status: "paid").count }
            .reject { |kind, times| Notification.where(kind: kind).count == times }.map { |kind, times| "#{kind} was told #{Notification.where(kind: kind).count} times, not #{times}" }
    wrong + Notification.where.not(kind: %w[package_bought package_renewed payout_paid]).group(:user_id, :kind, :lesson_id, :recurring_series_id, :data).having("COUNT(*) > 1").count.map do |(user, kind, lesson, _, data), times|
      "#{User.find(user).name} was told #{kind} #{times} times#{" about #{title(Lesson.find(lesson))}" if lesson}: #{data}"
    end
  end

  def stuck(now)
    wrong = lessons.where(status: %w[waiting_for_coach waiting_for_student], starts_at: ..now).map { "#{title(_1)} still waits for an answer" }
    CardPayment.open.includes(:lesson, group_class_place: :group_class).each do |payment|
      over = payment.occasion.ends_at < now - 1.hour || %w[cancelled declined expired].include?(payment.occasion.status)
      wrong << "#{title(payment.lesson || payment.group_class_place)} is over and S$#{payment.amount_cents / 100} is still #{payment.status}" if over
    end
    ours = CardPayment.where(status: "held").pluck(:intent_id)
    @bank.held.each { |id, cents| wrong << "Airwallex holds #{cents} on a card and HiCoach doesn't know (#{id})" unless ours.include?(id) }
    wrong + PackagePurchase.where(status: "starting", created_at: ..now - 2.days).map { "#{_1.payer.name}'s package never finished" } +
      PackagePurchase.paid.where(coach_profile: coaches, settled_at: nil).joins(:credit_batch).where(credit_batches: { expires_on: ...now.to_date - 1 })
                     .map { "#{_1.payer.name}'s credit ran out and the coach wasn't paid the rest" } +
      CardRefund.where(status: %w[starting failed], created_at: ..now - 1.day).map { "a refund of #{_1.amount_cents} is #{_1.status}" } +
      GroupClass.where(coach_profile: coaches, status: "open", settled_at: nil, ends_at: ..now - 1.hour).map { "the class of #{_1.starts_at.in_time_zone} was never settled" }
  end

  def tell
    @told ||= {}
    Notification.where.not(id: @told.keys).order(:created_at).includes(:user).each do |notice|
      @told[notice.id] = true
      puts "    #{notice.user.name}: #{notice.kind} | #{Push::Words.new(notice).message&.then { [ _1.title, _1.body ].join(' | ') }}"
    end
  end
end
