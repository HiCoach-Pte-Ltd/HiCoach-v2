module Payments
  # Lets a hold go: the payment is cancelled at Airwallex and nothing is taken from the card (spec,
  # "What happens to the held amount"). A hold that never reached Airwallex just closes. Money already taken is never
  # let go: it stays with a lesson that goes ahead, and becomes credit for one that doesn't (TakenEarly). For a place in a
  # class with nothing to pay it goes back to the card (PlaceMoneyBack), and the class is settled without it. What HiCoach
  # asked for itself without hearing back, for a lesson that then had nothing to pay, is staff's to settle (LeftOverPayment).
  class ReleaseHold
    # keep_held: leave a hold that is held as it is, and only close one still waiting.
    # set_aside: money the student disputes is set aside too, because somebody presses a button that pays what is owed
    # another way, or lets it go. Never for a job: the money pays what is owed if the dispute is won.
    def initialize(payment, now:, keep_held: false, set_aside: false)
      @payment = payment
      @now = now
      @keep_held = keep_held
      @set_aside = set_aside
    end

    # The CardPayment, released. Raises Unavailable when Airwallex can't be reached; the hold stays
    # as it was and CardHoldsJob tries again.
    def call
      let_go
      TakenEarly.let_go(@payment, now: @now) if @payment.held? && @payment.taken_early_at
      @payment
    rescue Unavailable
      return @payment if left_to_staff?

      # Airwallex won't cancel a payment whose money it took. Its message can have been lost, so what it says is recorded
      # here: it pays for the lesson or class, or it is money that paid for nothing (LeftOverPayment), which PlaceMoneyBack
      # sends back for a place in a class.
      raise unless @payment.intent_id && Payments.gateway.intent(@payment.intent_id).status == "SUCCEEDED"

      Sync.new(@payment, now: @now).call
      return @payment if @payment.taken_early_at || @payment.status == "charged"
      raise unless disputed_and_owed? || (@payment.subject.unpaid_charge && @payment.left_over_payment&.settled?)

      # What is owed can be paid another way: staff have dealt with that money, or the student's bank has it or may take it.
      # Then staff have it on their list (LeftOverPayment), also when the dispute is won after that. Won just now, a job can
      # have counted it meanwhile.
      @payment.with_lock { @payment.update!(status: "released", settled_at: @now) if CardPayment::OPEN_STATUSES.include?(@payment.status) }
      @payment
    end

    private

    def disputed_and_owed? = @set_aside && @payment.subject.unpaid_charge && @payment.with_the_bank?

    # Whether Airwallex took it for a place in a class, or a charge of HiCoach's did for a lesson, that has nothing to pay,
    # also when HiCoach had it as held, because Airwallex's answer or message was lost. It is recorded: a place's money for
    # PlaceMoneyBack to send back, a lesson's for staff.
    def left_to_staff?
      return false unless @payment.intent_id && nothing_to_pay?(@payment.subject)

      intent = Payments.gateway.intent(@payment.intent_id)
      return false unless intent.status == "SUCCEEDED"

      @payment.with_lock do
        next unless CardPayment::OPEN_STATUSES.include?(@payment.status)

        why = @payment.lesson_id ? LeftOverPayment::ASKED_FOR : LeftOverPayment::ONLY_HELD
        # What Airwallex took: all that was held, also when a charge asked for less. When it doesn't say, what was asked for.
        took = intent.captured_cents || @payment.charged_cents || intent.amount_cents
        LeftOverPayment.record(@payment, took, why)
        @payment.charged_cents &&= took
        @payment.left_to_staff!(now: @now)
        what = @payment.lesson_id ? "a lesson that has nothing to pay: staff must look at it" : "a place in a class that has nothing to pay. It goes back to the card"
        Rails.logger.error("Payment #{@payment.id}: Airwallex took money for #{what}.")
      end
      true
    end

    # Not a place that is still being joined or given: the class it is for is ahead. Of a lesson, only what a charge asked
    # for: other money is the lesson's, or credit (TakenEarly).
    def nothing_to_pay?(subject)
      return false if subject.unpaid_charge
      return @payment.asked_for? && Credits::Settle.gone_back?(subject) if subject.is_a?(Lesson)

      place = subject
      return false if %w[paying giving].include?(place.status) && place.group_class.status == "open"

      place.monthly || !place.to_pay? || GroupClasses::Price.place_cents(place).zero?
    end

    def let_go
      @payment.with_lock do
        next unless CardPayment::OPEN_STATUSES.include?(@payment.status) && @payment.taken_early_at.nil?
        next if @keep_held && @payment.held?

        Payments.gateway.release(@payment.intent_id) if @payment.intent_id
        @payment.update!(status: "released", settled_at: @now)
      end
    end
  end
end
