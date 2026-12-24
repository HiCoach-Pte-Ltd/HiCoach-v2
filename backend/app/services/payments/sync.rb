module Payments
  # Brings HiCoach's record of a hold in line with what Airwallex says about it, after one of
  # Airwallex's messages (Payments::Webhook). Only what Airwallex itself answers is believed.
  #
  # - Held at Airwallex, while HiCoach was still waiting for an answer or for the student's bank:
  #   the hold is recorded as held.
  # - Waiting for the student's bank at Airwallex, while HiCoach was still waiting for an answer:
  #   recorded as needing the student's approval.
  # - Cancelled at Airwallex (most cards drop a hold after 7 days), while HiCoach thought it open:
  #   recorded as released. The lesson then has no hold, and CardHoldsJob places a new one or
  #   cancels the lesson by the usual rules.
  # - Held at Airwallex, though HiCoach had let it go or seen it fail: let go at Airwallex too, so
  #   the student's money isn't kept blocked for nothing.
  # - Held at Airwallex after the student's bank approved it, but on a card that isn't Singapore's
  #   (Airwallex's form lets a student type any card): recorded as failed and let go at once. Only
  #   cards issued in Singapore are taken (decided 9 Dec 2026).
  # - Taken at Airwallex, while HiCoach was still waiting for the student's bank: Airwallex's form in the
  #   browser, or its card screen in the app, took the money as the bank approved, where it should have
  #   held it (holding is theirs to ask for: auto_capture false). For a lesson or place that is owed for,
  #   that is the payment the approval was for, so it is recorded as charged with the coach's earning, as
  #   Charge records one, and is never asked for again, on a card from abroad too: sending it back can cost a
  #   fee (spec, "Money taken early", 23 Dec 2026). For a lesson that only needed a hold it is kept as that
  #   lesson's payment, or as credit (TakenEarly), and for a place in a class still ahead as that place's. For a place
  #   that has nothing to pay it isn't recorded as paid but as money that paid for nothing (LeftOverPayment), and it goes
  #   back to the card (PlaceMoneyBack).
  #   Money the student disputes pays for nothing that is owed until the bank has decided: it stays owed (CardPayment#with_the_bank?).
  #   When less is owed by then than was taken, it pays what is owed. The rest of a lesson's is staff's to settle, and of a
  #   class's goes back to the card.
  #
  # HiCoach never takes money here, and no charge is undone.
  class Sync
    def initialize(payment, now:)
      @payment = payment
      @now = now
    end

    # The CardPayment. Raises Unavailable when Airwallex can't be asked.
    def call
      return @payment if @payment.intent_id.blank?

      intent = Payments.gateway.intent(@payment.intent_id)
      stray = early = false
      @payment.with_lock do
        case intent.status
        when "REQUIRES_CAPTURE" then stray = record_held(intent)
        when "REQUIRES_CUSTOMER_ACTION" then @payment.update!(status: "needs_action") if @payment.status == "starting"
        when "CANCELLED" then @payment.update!(status: "released", settled_at: @now) if open?
        when "SUCCEEDED" then early = record_taken(intent) if waiting?
        end
      end
      TakenEarly.follow(@payment, now: @now) if early
      Payments.gateway.release(@payment.intent_id) if stray
      @payment
    end

    private

    def open? = CardPayment::OPEN_STATUSES.include?(@payment.status)

    # Waiting for the money or the bank; or taken for a place that is owed for again; or held, with nothing asked of it: a charge says what it takes before it does.
    def waiting?
      %w[starting needs_action].include?(@payment.status) || owed_again? ||
        (@payment.held? && @payment.charged_cents.nil? && TakenEarly.for?(@payment.subject))
    end

    # Its money was taken for a place in a class that was given up, taken again by the same payer and is owed for now
    # (Unpaid.use_money_taken). Not while another payment for it is under way: the next press closes that one first.
    def owed_again?
      owed = @payment.subject.unpaid_charge
      @payment.status == "released" && @payment.left_over_payment&.settled? == false && !owed.nil? && !owed.paid? && owed.payer_id == @payment.payer_id &&
        !@payment.subject.card_payments.open.exists?
    end

    NOT_SINGAPORE = "card_not_singapore".freeze

    # True when Airwallex holds money HiCoach won't keep held: for a payment it had given up on, or
    # on a card it doesn't take.
    def record_held(intent)
      if @payment.status == "needs_action" && !card_taken?(intent)
        @payment.update!(status: "failed", failure_code: NOT_SINGAPORE, settled_at: @now)
        true
      elsif %w[starting needs_action].include?(@payment.status)
        @payment.update!(status: "held", held_at: @now)
        false
      else
        %w[failed released].include?(@payment.status)
      end
    end

    # Paid only where the lesson or place is owed for, the amount taken is the amount HiCoach asked for,
    # and nothing else has paid it meanwhile. True when nothing is owed for the lesson and the money is kept
    # for it. What is owed is marked paid here, under its own lock (Airwallex's message may be all that ever
    # arrives: the app can be closed before it says the screen finished), so staff can't cover or mark paid a lesson whose money has come, and whether
    # HiCoach covered the coach is read under that lock too.
    def record_taken(intent)
      subject = @payment.subject
      owed = subject.unpaid_charge
      if owed.nil? && TakenEarly.keeps?(@payment)
        TakenEarly.record(@payment, intent.amount_cents, now: @now)
        return TakenEarly.for?(subject)
      end

      # Less than is owed: the lesson was made longer while the bank's screen was open. It pays its part (TakenEarly.pay_part).
      # HiCoach has covered the coach for all of a covered one, so its money is HiCoach's and goes on as before.
      # Heard of while the student disputed it, all of it was left over, as below. What staff have settled of it stays on record.
      part = owed && TakenEarly.for?(subject) && owed.with_lock do
        next if intent.amount_cents >= owed.amount_cents || owed.covered? || not_paid_because(owed, subject, intent)

        LeftOverPayment.open.where(card_payment: @payment).destroy_all
        TakenEarly.record(@payment, intent.amount_cents, now: @now)
        true
      end
      return true if part

      why_not = LeftOverPayment::ONLY_HELD unless owed
      owed&.with_lock do
        next if (why_not = not_paid_because(owed, subject, intent))

        # The bank's screen asked for what the lesson cost when it was opened, or for the most a class could cost: less can be owed.
        due = [ owed.amount_cents, intent.amount_cents ].min
        @payment.update!(status: "charged", charged_cents: intent.amount_cents, settled_at: @now)
        # Heard of before it was owed, or while it was disputed, all of it was left over.
        @payment.left_over_payment&.destroy!
        leave(subject, intent.amount_cents - due)
        owed.update!(paid_at: @now)
        # HiCoach has already paid the coach for an unpaid lesson it covered: this money is HiCoach's.
        Charge.earn(subject, due, now: @now) unless owed.covered?
      end
      unless why_not
        Charge.tell_of_less(subject, intent.amount_cents, owed.amount_cents)
        return false
      end

      LeftOverPayment.record(@payment, intent.amount_cents, why_not)
      Rails.logger.error("Payment #{@payment.id} for #{subject.class.name.underscore.humanize.downcase} #{subject.id}: Airwallex took " \
                         "#{intent.amount_cents} cents. It isn't recorded as paid (#{why_not}): staff must look at it.")
      false
    end

    # What was taken above what is owed. A class's goes back to the card, as when it was taken before the class
    # (ClassCharge#leave; CardRefundsJob sends it). A lesson's is staff's to settle.
    def leave(subject, cents)
      return LeftOverPayment.record(@payment, cents, LeftOverPayment::OWED_LESS) if subject.is_a?(Lesson)

      @payment.card_refunds.create!(amount_cents: cents) if cents.positive?
    end

    # Why money Airwallex took for something owed can't be recorded as its payment; nil when it can.
    def not_paid_because(owed, subject, intent)
      if owed.paid? then "what was owed is paid already"
      elsif @payment.left_over_payment&.lock!&.settled? then "staff have settled it"
      elsif @payment.with_the_bank? then LeftOverPayment::DISPUTED
      elsif intent.amount_cents != @payment.amount_cents then "HiCoach asked for #{@payment.amount_cents} cents"
      elsif subject.card_payments.exists?(status: "charged") then "another payment has already paid for it"
      end
    end

    # The card the student's bank approved the payment on: one issued in Singapore or, when Airwallex
    # doesn't say where, the saved card itself, which was checked when it was saved.
    def card_taken?(intent)
      return Payments.card_allowed?(intent.issuer_country) if intent.issuer_country

      intent.consent_id.present? && intent.consent_id == @payment.payment_card.consent_id
    end
  end
end
