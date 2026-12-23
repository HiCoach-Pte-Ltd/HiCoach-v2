module Payments
  # Holds the card for a lesson (spec, "Charging and credits", 4 and 5): the part credits don't
  # cover, on the payer's saved card, with the student absent. Nothing is taken: the charge at the
  # lesson's end comes from the hold.
  #
  # The record is saved before Airwallex is asked and again after each answer, so a request that
  # dies half way is picked up by the next call: a payment Airwallex already made is looked up, not
  # made twice. One call at a time works on a lesson's hold (the row is locked while Airwallex
  # answers).
  class PlaceHold
    # A hold is due from 6 days before the lesson until it starts, when part of it is paid by card.
    # confirming: the login about to confirm a lesson link, whose credit pays first (Lessons::Payment).
    def self.due?(lesson, now, confirming: nil)
      Payments.on? && lesson.starts_at > now && lesson.starts_at <= now + Lessons::Payment::HOLD_DAYS_BEFORE.days &&
        Lessons::Payment.new(lesson, now: now, confirming: confirming).card_cents.positive?
    end

    # When a lesson must have its hold: 24 hours before it starts, or when the student's free
    # cancellation ends if that is earlier (a 48 or 72-hour window), so a cancellation that is
    # charged always has a hold to charge. A lesson still without one then is cancelled
    # (CardHoldsJob): no lesson goes ahead without its money held (decided 8 Dec 2026).
    DEADLINE_BEFORE = 24.hours

    def self.deadline(lesson) = [ lesson.starts_at - DEADLINE_BEFORE, lesson.cancellation_window_closes_at ].min

    # The saved card a hold goes on, or nil for someone who has none (or was never set up to pay by card).
    def self.card_for(payer) = (payer.payment_cards.active.first if payer&.airwallex_customer_id)

    # Booked before payments were on, by someone never set up to pay by card: nothing is held or taken for it. Not a payer
    # moved from the old app, who has no card like one whose card didn't move, and not a lesson that came to need a card.
    def self.left_alone?(lesson)
      !(lesson.payer&.airwallex_customer_id || lesson.payer&.moved_from_v1? || came_to_need_card?(lesson))
    end

    # Credit paid for all of it when it was booked, so no card was asked for, and then staff made it longer than the
    # credit (Admin::ChangeLesson).
    def self.came_to_need_card?(lesson)
      LessonChange.where(lesson: lesson).where("(was->>'card_cents')::int = 0 AND (became->>'card_cents')::int > 0").exists?
    end

    # payer: whose card; the lesson's payer unless a lesson link is being confirmed by a new student.
    def initialize(lesson, now:, payer: lesson.payer)
      @lesson = lesson
      @payer = payer
      @now = now
    end

    # The CardPayment: held, needs_action or failed. Nil when the payer has never saved a card (a
    # lesson booked before payments were on). A card that has expired since is still tried, so the
    # bank's answer decides. Raises Unavailable when Airwallex can't be reached or answers something
    # unexpected; the record stays "starting" and the next call carries on from it. Raises AccountOff
    # (an Unavailable) for a payer whose account is switched off: their card is never held.
    def call
      Identity::Access.check_payer!(@payer)
      payment = on_card_now(open_payment) || start
      return payment if payment.nil? || payment.status != "starting"

      # Two steps, the payment's id at Airwallex saved before the hold is asked for: a server that stops in the
      # moment Airwallex has held the money leaves a payment the next call finds. In one step the id was lost with
      # the rest, and the card was held a second time (23 Dec 2026).
      payment.with_lock { make(payment) if payment.status == "starting" && payment.intent_id.nil? }
      payment.with_lock { (hold = ask(payment)) && finish(payment, hold) if payment.status == "starting" }
      # The card was replaced while its bank said no, or another call let this payment go for the new card meanwhile: the
      # new one is asked. This can't go round: a payment is always started on the card there is, so each round needs the
      # card to have been replaced once more.
      %w[failed released].include?(payment.status) && on_old_card?(payment) ? call : payment
    rescue AccountOff
      raise
    rescue Unavailable => e
      # Callers tell the student or coach only that it didn't work, so why is recorded here.
      Rails.logger.warn("PlaceHold: hold for #{name} #{@lesson.id} not placed: #{e.message}")
      raise
    end

    private

    def gateway = Payments.gateway

    def open_payment = @lesson.card_payments.open.first

    # The payment follows the card its payer has now (23 Dec 2026). One still waiting on a card they have replaced is let
    # go, and nil is returned so the new card is asked; before, the old card was declined, or never approved, and the
    # lesson was cancelled although the new card is good. Airwallex is asked first: money it already holds stays held,
    # whichever card it is on, so there are never two holds. When it can't be asked, or won't let go, it raises and
    # nothing new is started.
    #
    # Not once the lesson or class has started: the payment is then left as it is, so what isn't paid at the end is owed,
    # and Pay now charges the new card (Unpaid.settle). Charging it here by itself, or waiting here for an old payment
    # Airwallex won't let go, left the coach unpaid with nothing owed (docs/decisions-to-check.md, M118).
    def on_card_now(payment)
      return payment if payment.nil? || payment.held? || !on_old_card?(payment)

      Sync.new(payment, now: @now).call
      return payment if payment.held?

      ReleaseHold.new(payment, now: @now, keep_held: true).call
      # Taken early for less than the lesson costs now, so it is credit that pays its part (TakenEarly.split): the new card
      # is asked for the rest.
      @lesson.reload if payment.status == "credited"
      payment unless %w[released failed credited].include?(payment.status)
    end

    # Whether the payer has another card now, with the lesson still to start.
    def on_old_card?(payment)
      return false if occasion.starts_at <= @now

      card = self.class.card_for(@payer) if payment.payer_id == @payer&.id
      card.present? && card.id != payment.payment_card_id
    end

    # What a class's hold does differently (ClassHold): when it is, what it is for, how much, and its name.
    def occasion = @lesson
    def what_for = { lesson: @lesson, amount_cents: Lessons::Payment.new(@lesson, now: @now, confirming: @payer).card_cents }
    def name = "lesson"

    def start
      card = self.class.card_for(@payer)
      return nil unless card

      CardPayment.create!(payer: @payer, payment_card: card, status: "starting", **what_for)
    rescue ActiveRecord::RecordNotUnique
      # Another call started it a moment ago.
      open_payment
    end

    # Makes the payment at Airwallex. Nothing is held by this.
    def make(payment)
      payment.update!(intent_id: gateway.create_payment(customer_id: payment.payer.airwallex_customer_id, amount_cents: payment.amount_cents,
                                                        order_id: "#{name}-#{payment.id}"))
    end

    # Asks for the hold, unless Airwallex already has its answer: an earlier call may have asked and never heard it,
    # or stopped, or be the one that got in between the two steps above. A payment that waits for the student's
    # approval isn't asked for again: Airwallex may refuse that, and the student would never be told to approve it.
    # Nil when Airwallex took the money in place of holding it: the lesson keeps it, and nothing is asked for.
    def ask(payment)
      intent = gateway.intent(payment.intent_id)
      case intent.status
      when "REQUIRES_CAPTURE" then return Hold.new(status: "held", failure_code: nil)
      when "REQUIRES_CUSTOMER_ACTION" then return Hold.new(status: "needs_action", failure_code: nil)
      when "SUCCEEDED"
        if TakenEarly.for?(@lesson)
          TakenEarly.record(payment, intent.amount_cents, now: @now)
          return
        end
      end

      gateway.confirm_hold(payment.intent_id, customer_id: payment.payer.airwallex_customer_id, consent_id: payment.payment_card.consent_id)
    end

    def finish(payment, hold)
      case hold.status
      when "held" then payment.update!(status: "held", held_at: @now)
      when "needs_action" then payment.update!(status: "needs_action")
      else payment.update!(status: "failed", failure_code: hold.failure_code, settled_at: @now)
      end
      payment
    end
  end
end
