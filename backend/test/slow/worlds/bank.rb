# Airwallex, keeping its own books: what was held, taken, given back, taken by a cardholder's bank, and sent to coaches.
class SimBank < Payments::Fake
  Book = Struct.new(:id, :customer, :order, :amount, :held_at, :taken, :taken_at, :let_go, :disputed, :dispute_moved_at)
  attr_reader :book, :declines, :asks, :messages, :captures_at_once, :faults
  attr_accessor :fault_rate, :account_closed, :now

  def initialize(random)
    super()
    @random = random
    @lock = Monitor.new
    @book = {}
    @declines = {}  # customer => code
    @asks = {}      # customer => true
    @messages = []  # events Airwallex would send
    @fault_rate = 0
    @faults = Hash.new(0)
    @account_closed = {}
    @balance = 0
    @captures_at_once = false
  end

  def quietly = (was, @quiet = @quiet, true; yield).tap { @quiet = was }

  def create_payment(customer_id:, amount_cents:, order_id:)
    super.tap { |id| @book[id] = Book.new(id, customer_id, order_id, amount_cents, nil, 0, nil, false, 0) }
  end

  def confirm_hold(intent_id, customer_id:, consent_id:)
    self.decline_with = @declines[customer_id]
    self.needs_action = @asks[customer_id]
    raise "SIM: hold confirmed twice #{intent_id}" if @book[intent_id].taken.positive?
    super.tap { |h| if h.status == "held" then @book[intent_id].held_at = Time.current; say("payment_intent.requires_capture", intent_id) end }
  end

  def approve(intent_id, at_once: false, **o)
    @lock.synchronize do
      super(intent_id, **o)
      @book[intent_id].held_at = Time.current
      say("payment_intent.requires_capture", intent_id)
      quietly { capture(intent_id, @book[intent_id].amount) } if at_once
    end
  end

  def capture(intent_id, amount)
    before = @captured.size
    super
    if @captured.size > before
      b = @book[intent_id]
      b.taken += amount
      b.taken_at = Time.current
      @balance += amount
      line(intent_id, "PAYMENT", amount, fee: (amount * BigDecimal("0.033")).round + 50)
      say("payment_intent.succeeded", intent_id)
    end
    nil
  end

  def release(id) = super.tap { @book[id].let_go = true; say("payment_intent.cancelled", id) }
  # The bank lets a hold lapse by itself.
  def lapse(id) = @lock.synchronize { intent_becomes(id, "CANCELLED"); @book[id].let_go = true; say("payment_intent.cancelled", id) }

  # The bank or its owner ended the permission to charge the card.
  def stop_card(id)
    @consents[id] = @consents.fetch(id).with(status: "DISABLED")
    say("payment_consent.disabled", id)
  end

  def send_payout(recipient_id:, amount_cents:, **o)
    before = @payouts.size
    super
  ensure
    line(@payouts.keys.last, "PAYOUT", -amount_cents) if before && @payouts.size > before
  end

  def create_refund(intent_id, amount_cents:, request_id:)
    before = @refunds.size
    super
  ensure
    # Also when the answer was lost on the way: the money went (902AL, 934U).
    if before && @refunds.size > before
      @balance -= amount_cents
      line(@refunds.keys.last, "REFUND", -amount_cents)
    end
  end
  def refund_becomes(id, state, **o)
    r = @refunds.fetch(id)
    if state == "FAILED" && r[:state] != "FAILED"
      @balance += r[:amount_cents]
      line(id, "REFUND_FAILURE", r[:amount_cents])
    end
    super
  end

  def dispute_moves(id, intent_id:, stage:, status:, amount_cents:)
    was = @disputes[id]
    took = ->(d) { d && !%w[WON REVERSED].include?(d.status) && (%w[CHARGEBACK PRE_ARBITRATION ARBITRATION].include?(d.stage) || (d.stage == "PRE_CHARGEBACK" && %w[ACCEPTED LOST].include?(d.status))) }
    dispute_becomes(id, intent_id: intent_id, stage: stage, status: status, amount_cents: amount_cents)
    @book[intent_id].dispute_moved_at = Time.current
    a, b = took[was] || false, took[@disputes[id]] || false
    if b && !a then @book[intent_id].disputed += amount_cents; @balance -= amount_cents; line(id, "DISPUTE", -amount_cents) end
    if a && !b then @book[intent_id].disputed -= amount_cents; @balance += amount_cents; line(id, "DISPUTE_REVERSAL", amount_cents) end
    @messages << { name: "payment_dispute.#{status.downcase}", data: { object: { id: id, payment_intent_id: intent_id } } }
  end

  # A transfer that was asked for and failed comes back to the balance.
  def settle(random)
    @payouts.each do |id, p|
      next unless p[:state] == "SCHEDULED" && random.rand < 0.5
      if @account_closed[p[:recipient_id]] || random.rand < 0.08
        payout_becomes(id, "FAILED", failure_reason: "account closed"); @balance += p[:amount_cents]; line(id, "PAYOUT_FAILURE", p[:amount_cents])
      else payout_becomes(id, "PAID")
      end
      @messages << { name: "payout.transfer.#{p[:state].downcase}", data: { request_id: p[:request_id], id: id } }
    end
    @refunds.each do |id, r|
      next unless r[:state] == "RECEIVED" && random.rand < (ENV["REFUND_LATE"] ? 0.04 : 0.3)
      refund_becomes(id, random.rand < (ENV["REFUND_FAILS"] || 0.1).to_f ? "FAILED" : "SETTLED")
    end
  end

  # Airwallex's own list of what moved, for BooksJob.
  def line(id, type, cents, fee: 0) = (@lines ||= []) << [ id, type, cents, fee, Time.current ]
  def transactions(from:)
    check!
    (@lines || []).select { _1.last >= from }.map { |id, type, cents, fee, at| Payments::Transaction.new(source_id: id, type: type, amount_cents: cents, fee_cents: fee, currency: "SGD", at: at) }
  end

  # A refund staff make in Airwallex's web app, for an enquiry they accepted. HiCoach isn't told of it.
  def web_refund(intent, cents)
    was, @quiet = @quiet, true
    refund_in_web_app(intent, cents, state: "RECEIVED")
  ensure
    @quiet = was
  end
  # Those made for an enquiry that staff haven't recorded in HiCoach.
  def web_refunds = @refunds.select { |_, r| r[:request_id].nil? && r[:state] != "FAILED" }
  def unrecorded = web_refunds.except(*CardDispute.pluck(:recorded_refund_ids).flatten, *by_hand)
  # The ids of those made for something else, such as a report about the lesson (M177).
  def by_hand = @by_hand ||= []

  def say(name, id) = @messages << { name: name, data: { object: { id: id } } }

  def refunded(intent) = @refunds.values.select { _1[:intent_id] == intent && _1[:state] != "FAILED" }.sum { _1[:amount_cents] }
  def held_now = @intents.values.select { _1.status == "REQUIRES_CAPTURE" }.map(&:id)
  def status(id) = @intents[id]&.status
end

# Calls that fail at random, before anything happens or after it (the answer is lost). In front of SimBank's own methods: written
# inside the class, they were replaced by its capture, create_payment, confirm_hold, release and create_refund (found 23 Dec).
module Faulty
  # An answer lost at 23:55 is found out by HiCoach's 00:00 run (seed 915AS): the day's check leaves it for the next day's.
  def just_lost?(now) = !!@last_lost && @last_lost > now - 30.minutes
  # RARE=0.25: money moves rarely, so at the usual rate no refund or payout ever failed (seed 907).
  RATES = ENV["RARE"] ? %i[create_refund send_payout capture release find_refund find_payout].to_h { [ _1, ENV["RARE"].to_f ] } : {}
  %i[create_customer card_setup intent consent disable_consent create_payment confirm_hold capture release create_refund refund find_refund
     create_recipient delete_recipient send_payout payout find_payout balance_cents dispute].each do |name|
    define_method(name) do |*a, **o|
      @lock.synchronize do
        next super(*a, **o) if @inside || @quiet || !@fault_rate.positive? || @random.rand >= RATES.fetch(name, @fault_rate)
        kind = @random.rand(2)
        @faults[[ name, kind.zero? ? :before : :after ]] += 1
        raise Payments::Unavailable, "timed out before (sim)" if kind.zero?
        begin
          @inside = true
          super(*a, **o)
        ensure
          @inside = false
        end
        @last_lost = Time.current
        raise Payments::Unavailable, "the answer was lost (sim)"
      end
    end
  end
end
SimBank.prepend(Faulty)
