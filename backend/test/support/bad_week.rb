require "support/books"

# A week of everything that moves money, for the tests of bad days: lessons and a class held and charged, a late and a
# free cancellation, a card that is declined, one the bank asks about, a package that renews, a refund, and Sunday's
# payouts. A test that includes it starts it with run_week and says what goes wrong.
#
# Whoever is in the middle of something when it goes wrong (a server killed, a payment that can't be reached) tries
# again ten minutes later, as people do; what a job was in the middle of is only ever finished by later runs.
module BadWeek
  extend ActiveSupport::Concern
  include Books

  STARTS = "2027-01-05 09:00" # a Tuesday
  ENDS = "2027-01-13 12:00"

  # The process is gone: nothing after this line runs, and nothing rescues it.
  class Killed < Exception; end # rubocop:disable Lint/InheritException -- as the real thing, it is no StandardError

  # Books' bank, where one call goes wrong. fault: [which call of the week, :killed_before, :killed_after or :lost]
  # (the answer never came).
  class BadBank < Books::Bank
    ASKED = %i[create_payment confirm_hold release capture create_refund send_payout].freeze
    attr_accessor :fault
    attr_reader :calls

    def initialize
      super
      @calls = []
    end

    ASKED.each do |name|
      define_method(name) do |*args, **options|
        check!
        @calls << name
        kind = fault.last if fault&.first == @calls.size
        raise Killed if kind == :killed_before

        answer = super(*args, **options)
        raise Killed if kind == :killed_after
        raise Payments::Unavailable, "the answer was lost" if kind == :lost

        answer
      end
    end
  end

  included do
    setup do
      travel_to t(STARTS)
      Lesson.where(status: %w[confirmed waiting_for_coach waiting_for_student]).update_all(status: "declined")
      RecurringSeries.update_all(status: "cancelled")
      CoachEarning.delete_all
      Notification.delete_all
      @queue_was = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = @queue = ClockQueue.new
      Payments.gateway = @bank = BadBank.new
      Rails.error.subscribe(@errors = Errors.new)
      @tennis = sports(:tennis)
      @staff = User.create!(email: "ops@hicoach.app", name: "Ops")
      StaffMember.create!(email: @staff.email, user: @staff, approves_payouts: true)
      @mia, @ned = coach("Mia Seah", "mia-seah"), coach("Ned Ong", "ned-ong")
      @ann, @ben, @cat, @dan, @eve, @fay, @gil, @hal, @kim = %w[Ann Ben Cat Dan Eve Fay Gil Hal Kim].map { student(_1) }
      @bank.declines << @fay.airwallex_customer_id
      @bank.asks_first << @kim.airwallex_customer_id
    end

    teardown do
      Rails.error.unsubscribe(@errors)
      Payments.gateway = nil
      ActiveJob::Base.queue_adapter = @queue_was
    end
  end

  # jobs_off: [from, to], while the machine that runs the jobs is stopped. The block is given the clock at every step.
  def run_week(jobs_off: nil, until_: ENDS)
    plan = week
    stops = (0..).lazy.map { t(STARTS) + (_1 * 2).hours }.take_while { _1 <= t(until_) }.to_a
    clocks = stops + plan.keys + plan.keys.map { _1 + 5.minutes }
    until clocks.empty?
      clock = clocks.uniq!&.min || clocks.min
      raise "Somebody is still trying again long after the week: #{@refused&.last}" if clock > t(until_) + 3.days

      clocks.delete(clock)
      travel_to clock
      yield clock if block_given?
      plan.delete(clock)&.each do |act|
        next unless (wait = again_in(&act))

        (plan[clock + wait] ||= []) << act
        clocks << clock + wait
      end
      run_jobs unless jobs_off&.then { |from, to| clock >= t(from) && clock < t(to) }
      tell if ENV["TELL"]
    end
  end

  # Every message Airwallex could send about every payment and payout there has been so far: the newest first, each
  # twice, and again however long ago it was. Without this the week runs with no message ever arriving.
  def every_message
    events = CardPayment.where.not(intent_id: nil).pluck(:intent_id).concat(PackagePurchase.where.not(intent_id: nil).pluck(:intent_id))
                        .map { { name: "payment_intent.succeeded", data: { object: { id: _1 } } } }
    events += Payout.pluck(:request_id).map { { name: "payout.transfer.paid", data: { request_id: _1 } } }
    events.reverse.flat_map { [ _1, _1 ] }.each do |event|
      body, stamp = event.to_json, (Time.current.to_f * 1000).to_i.to_s
      Payments::Webhook.new(body: body, timestamp: stamp, signature: OpenSSL::HMAC.hexdigest("SHA256", Payments::Webhook.secret, stamp + body), now: Time.current).call
    end
  end

  def wrong_books
    now = Time.current
    wrong_money + wrong_lessons(now) + wrong_credit + wrong_wallets(now) + wrong_notices + stuck(now) + never_happened
  end

  # What this week is there to show: whatever went wrong, all of it happened in the end.
  def never_happened
    paid = ->(who, at) { lesson(who, at).card_payments.exists?(status: "charged") }
    { "Ann's lesson was charged" => paid.(@ann, "2027-01-07 10:00"), "Ben's late cancellation was charged" => paid.(@ben, "2027-01-06 18:00"),
      "Dan's lesson was charged" => paid.(@dan, "2027-01-12 10:00"), "Kim's lesson was charged" => paid.(@kim, "2027-01-09 11:00"),
      "the class was charged" => places.joins(:card_payments).where(card_payments: { status: "charged" }).count == 2,
      # A renewal is tried once: one cut short before the card was asked isn't tried again, and Cat is told so.
      "Cat's package renewed, or Cat was told that it didn't" => PackagePurchase.paid.where(payer: @cat).count == 2 ||
                                                                 Notification.exists?(user: @cat, kind: "package_renewal_stopped"),
      "Ann had the money back" => CardRefund.where(status: "done").count == 1,
      "Mia was paid" => @mia.withdrawals.exists?(status: "paid") }.reject { _2 }.map { "never happened: #{_1.first}" }
  end

  def tell
    @told ||= {}
    Notification.where.not(id: @told.keys).order(:created_at).includes(:user).each do |notice|
      @told[notice.id] = true
      puts "#{Time.current.strftime('%a %H:%M')} #{notice.user.name}: #{notice.kind} | #{Push::Words.new(notice).message&.then { [ _1.title, _1.body ].join(' | ') }}"
    end
  end

  private

  def run_jobs
    @bank.settle_transfers
    [ -> { @queue.run_due }, *[ LapseRequestsJob, ClassPaymentsJob, CardChargesJob, CardHoldsJob, PayoutsJob, CardRefundsJob, PackageCreditsJob, ExtendSeriesJob ].map { |job| -> { job.perform_now } } ].each do |run|
      run.call
    rescue Killed
      nil
    end
  end

  # Nil when it is done, or can't be; else how long until they try it again. What was cut short, or needs something that
  # was, comes again soon; staff who were told no look again later.
  def again_in
    yield
    nil
  rescue Killed, Payments::Unavailable, ActiveRecord::RecordNotFound
    10.minutes
  rescue Requests::Refused, Admin::Refused => e
    (@refused ||= []) << e.message
    if e.message.match?(/right now|in a minute/) then 10.minutes
    elsif e.is_a?(Admin::Refused) then 2.hours
    end
  end

  def week
    acts = lambda do |at, *list|
      [ t(at), list ]
    end
    book = lambda do |who, at|
      [ -> { ask(who, at) unless Lesson.where(payer: who, starts_at: t(at)).where.not(status: "cancelled").exists? },
        -> { accept(who, at) if lesson(who, at).status == "waiting_for_coach" } ]
    end
    [
      acts.(STARTS, *book.(@ann, "2027-01-07 10:00"), *book.(@ben, "2027-01-06 18:00"), *book.(@dan, "2027-01-12 10:00"), *book.(@eve, "2027-01-08 14:00"),
            *book.(@kim, "2027-01-09 11:00"), -> { buy_twos },
            -> { @class ||= group_class("2027-01-08 18:00", weekly: false) }, *[ @gil, @hal ].map { |who| -> { join(@class, who) unless places.confirmed.exists?(payer: who) } }),
      acts.("2027-01-05 09:30", -> { ask(@fay, "2027-01-09 16:00") }),
      acts.("2027-01-05 20:00", -> { approve(@kim, "2027-01-09 11:00") }),
      acts.("2027-01-06 10:30", -> { cancel(@ben, "2027-01-06 18:00") unless lesson(@ben, "2027-01-06 18:00").status == "cancelled" }),
      acts.("2027-01-06 11:30", *book.(@cat, "2027-01-20 09:00"), *book.(@cat, "2027-01-21 09:00")),
      acts.("2027-01-06 12:30", -> { cancel(@eve, "2027-01-08 14:00") unless lesson(@eve, "2027-01-08 14:00").status == "cancelled" }),
      acts.("2027-01-07 11:02"),
      acts.("2027-01-07 13:30", -> { Disagreements::Write.new(lesson(@ann, "2027-01-07 10:00"), user: @ann, side: "student", text: "It was half an hour.", now: Time.current).call }),
      acts.("2027-01-08 09:30", -> { decide(lesson(@ann, "2027-01-07 10:00").reload_disagreement) }),
      acts.("2027-01-09 12:30", -> { Coach::Withdraw.new(@mia, now: Time.current).call if @mia.withdrawals.none? }),
      acts.("2027-01-10 10:30", -> { Payouts::Approve.new(staff: @staff, now: Time.current).call if Payouts::List.new(now: Time.current).ready.any? })
    ].to_h
  end

  # Killed once it was decided, staff see that it is and leave it: the jobs send the refund.
  def decide(disagreement)
    return if disagreement.outcome

    Disagreements::Decide.new(disagreement, choice: "refunded-30", decision: "It was.", by: @staff, now: Time.current).call
  end

  # Cat presses Buy on the same link each time.
  def buy_twos
    @link ||= PackageLink.create!(coach_profile: @mia, package: package(2, 16_000))
    Packages::Buy.new(@link, @cat, now: Time.current, auto_renew: true).call
  end

  def approve(user, at)
    wanted = lesson(user, at)
    return if wanted.card_payments.exists?(status: "held")

    approval = Payments::Approval.new(wanted, user, now: Time.current)
    intent = approval.start[:intent_id]
    @bank.approve(intent)
    approval.finish(intent)
  end
end
