module Student
  # How a past lesson, or a past place in a group class, was paid, for the student or parent looking at
  # it (spec, "Lesson history", Joshua, 11 Dec 2026): "S$80 charged to your card", "1 h of credit
  # used", "S$40 charged to Tom's card, S$40 went back". It is read from what really happened
  # (CardPayment, CardRefund, UnpaidCharge, CreditBatch), never worked out from the price. A lesson
  # that ended a moment ago and isn't charged yet says the credit reserved for it and what the card
  # still pays: "30 min of credit reserved, S$40 not charged yet".
  class PaymentLine
    # The records call reads, to load with a list of lessons or places.
    LESSON_RECORDS = [ :payer, :cancellation, :unpaid_charge, :credit_batches, :lost_hold, :disagreement,
                       { card_payments: %i[card_refunds card_disputes] } ].freeze
    PLACE_RECORDS = [ :payer, :unpaid_charge, { month_share: { class_month: :card_refunds } }, { card_payments: %i[card_refunds card_disputes] } ].freeze

    # subject: a Lesson or a GroupClassPlace.
    def initialize(subject, user)
      @subject = subject
      @user = user
    end

    # The line, or nil when there is nothing to say: payments are off and nothing was recorded.
    def call
      return monthly if monthly?
      return old_app if old_app

      parts = [ credit_used, *card, *owed, to_charge ].compact
      parts << credit_back if credit_back
      parts.any? ? parts.join(", ").upcase_first : nothing_recorded
    end

    # What it cost, for History: "1 h of credit", "30 min of credit, S$40", "S$80, S$40 back",
    # "Cancelled", "Cancelled, S$80". Credit that came back is a sentence of its own: "Cancelled. Your 1 h of credit
    # came back", "S$80. 30 min of credit came back". The lesson's page has the whole line (call).
    def short
      return [ ("Cancelled" if cancelled?), "#{yours? ? 'Your' : "#{payer_name}'s"} #{credit_back}" ].compact.join(". ") if all_credit_back?

      cost = [ ("cancelled" if cancelled?), *(monthly? ? "paid monthly" : old_app&.downcase_first || short_parts) ].compact.join(", ").upcase_first
      [ cost.presence, credit_back ].compact.join(". ").presence
    end

    private

    def monthly? = !lesson? && @subject.monthly
    def old_app = (Copy.old_app_paid(@subject) if lesson?)

    def short_parts
      parts = [ (Copy.credits(credit_minutes) if credit_minutes), *short_card, to_charge ].compact
      return parts if parts.any?
      return [] unless to_pay?

      if lesson? && Cancellations::Rules.free?(@subject) then [ "free" ]
      elsif still_to_charge? then [ "not charged yet" ]
      else []
      end
    end

    # The lesson took credit alone, and as much came back.
    def all_credit_back? = !monthly? && !old_app && minutes_back && minutes_back == credit_minutes && short_card.empty? && to_charge.nil?

    # What the card paid and what went back to it, or what is owed.
    def short_card
      unpaid = @subject.unpaid_charge
      if charged
        back = charged.refunded_cents + charged.card_disputes.select(&:money_taken?).sum(&:amount_cents)
        [ Copy.money(charged.charged_cents), ("#{Copy.money(back)} back" if back.positive?) ]
      elsif unpaid.nil? then []
      elsif !unpaid.paid? then [ "#{Copy.money(unpaid.amount_cents)} to pay" ]
      elsif unpaid.paid_to == UnpaidCharge::NOBODY then [ "nothing to pay" ]
      else [ Copy.money(unpaid.amount_cents) ]
      end
    end

    def lesson? = @subject.is_a?(Lesson)
    def yours? = @subject.payer_id == @user.id
    def payer_name = Copy.first_name(@subject.payer.name)
    def coach_name = Copy.first_name((lesson? ? @subject : @subject.group_class).coach_profile.user.name)
    def charged = @charged ||= @subject.card_payments.find { _1.status == "charged" }

    # A class the month's payment covers: "Paid monthly", or with the coach cancelling it "Paid monthly, S$45 came off a
    # later month".
    def monthly
      share = @subject.month_share
      return "Paid monthly" unless share&.status == "back"

      went = if share.taken_off_id then "came off a later month"
      # Said of each class of the month that went back (ClassMonth#back_words).
      elsif share.refunded_at && (failed = share.class_month.card_refunds.select(&:failed?)).any?
        failed.all?(&:settled_by_hand?) ? "was settled another way" : "couldn't be sent back"
      elsif share.refunded_at then "went back to #{yours? ? 'your' : "#{payer_name}'s"} card"
      else "comes off a later month"
      end
      "Paid monthly, #{Copy.money(share.cents)} #{went}"
    end

    def cancelled? = @subject.status == "cancelled" || (!lesson? && @subject.group_class.status == "cancelled")

    # A lesson or class that went ahead, or a cancellation that is charged.
    def to_pay?
      return @subject.to_pay? unless lesson?

      @subject.status == "cancelled" ? @subject.cancellation&.charged? : true
    end

    # Ended a moment ago, waiting for the coach's answer to a report, or cancelled late a moment ago: the charge comes after.
    def still_to_charge?
      return false unless Payments.on?
      return @subject.group_class.settled_at.nil? unless lesson?

      @subject.status == "confirmed" || @subject.card_payments.any?(&:held?) ||
        (@subject.status == "cancelled" && charged.nil? && Payments::Charge.still_to_charge(id: @subject.id, now: Time.current).any?)
    end

    def credit_minutes
      return unless lesson? && to_pay? && @subject.reserved_credit_minutes.positive?

      [ @subject.reserved_credit_minutes, @subject.duration_minutes ].min
    end

    # "Reserved" until the lesson is charged: it is used then.
    def credit_used
      return unless credit_minutes

      minutes = Copy.duration(credit_minutes)
      verb = @subject.status == "confirmed" ? "reserved" : "used"
      yours? ? "#{minutes} of credit #{verb}" : "#{minutes} of #{payer_name}'s credit #{verb}"
    end

    # The card's part of a lesson that takes credit and is still to be charged: "S$40 not charged yet".
    def to_charge
      return unless credit_minutes && still_to_charge? && charged.nil? && @subject.unpaid_charge.nil?

      cents = Lessons::Payment.new(@subject, now: Time.current).card_cents
      "#{Copy.money(cents)} not charged yet" if cents.positive?
    end

    # What was charged, then what went back: sent by HiCoach, or taken back by the payer's bank. A refund that failed
    # hasn't gone back.
    def card
      return [] unless charged

      failed, refunds = charged.card_refunds.partition(&:failed?)
      settled, failed = failed.partition(&:settled_by_hand?)
      back, stuck, by_hand = [ refunds, failed, settled ].map { _1.sum(&:amount_cents) }
      disputed = charged.card_disputes.select(&:money_taken?).sum(&:amount_cents)
      [ "#{Copy.money(charged.charged_cents)} charged to #{yours? ? 'your' : "#{payer_name}'s"} card",
        ("#{Copy.money(back)} #{refunds.all? { _1.status == 'done' } ? 'went' : 'is going'} back" if back.positive?),
        ("#{Copy.money(stuck)} couldn't be sent back" if stuck.positive?),
        ("#{Copy.money(by_hand)} was settled another way" if by_hand.positive?),
        ("#{Copy.money(disputed)} taken back by the bank" if disputed.positive?) ]
    end

    def owed
      unpaid = @subject.unpaid_charge
      return [] if unpaid.nil? || charged

      amount = Copy.money(unpaid.amount_cents)
      return [ "#{amount} not paid yet" ] unless unpaid.paid?

      case unpaid.paid_to
      when "hicoach" then [ "#{amount} paid to HiCoach" ]
      when "coach" then [ "#{amount} paid to #{coach_name}" ]
      when UnpaidCharge::NOBODY then [ "nothing to pay" ]
      else []
      end
    end

    # Credit given back for this lesson: by the rules for weather, by the coach, or by HiCoach.
    def minutes_back = (@subject.credit_batches.sum(&:minutes).nonzero? if lesson?)

    def credit_back = ("#{Copy.credits(minutes_back)} came back" if minutes_back)

    def nothing_recorded
      if !to_pay? then "Nothing charged"
      elsif lesson? && Cancellations::Rules.free?(@subject) then "Free"
      elsif still_to_charge? then "Not charged yet"
      elsif Payments.on? then "Not charged through HiCoach"
      end
    end
  end
end
