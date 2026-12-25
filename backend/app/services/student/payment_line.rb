module Student
  # How a past lesson, or a past place in a group class, was paid, for the student or parent looking at
  # it (spec, "Lesson history", Joshua, 11 Dec 2026): "S$80 charged to your card", "1 credit used,
  # 9 left" (Credits::Said), "S$40 charged to Tom's card, S$40 went back". It is read from what really happened
  # (CardPayment, CardRefund, UnpaidCharge, CreditBatch), never worked out from the price. A lesson
  # that ended a moment ago and isn't charged yet says the credit reserved for it and what the card
  # still pays: "30 min of credit reserved, S$40 not charged yet". What the payer's bank does with the money only the payer
  # reads: the other parent reads what was charged and what HiCoach sent back.
  class PaymentLine
    # The records call reads, to load with a list of lessons or places.
    LESSON_RECORDS = [ :payer, :cancellation, :unpaid_charge, :credit_batches, :lost_hold,
                       { disagreement: :card_refunds, card_payments: %i[card_refunds card_disputes left_over_payment], credit_uses: Credits::FREED_READS } ].freeze
    PLACE_RECORDS = [ :payer, :unpaid_charge, :no_show_report, :disagreement, { month_share: { class_month: :card_refunds } }, { card_payments: %i[card_refunds card_disputes left_over_payment] } ].freeze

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
      # Credit came back at once, and the charge comes a few minutes later: rain, say.
      parts << "not charged yet" if parts.empty? && refunded && charge_to_come?
      parts << refunded if refunded
      parts << Payments::TakenEarly.earlier_line(@subject) if lesson? && Payments::TakenEarly.earlier_credit(@subject).any?
      parts << left_over if left_over
      line = parts.any? ? parts.join(", ").upcase_first : nothing_recorded
      [ line, (Credits.bank_line(@subject) if lesson? && yours?) ].compact.join(". ").presence
    end

    # What it cost, for History: "1 credit used, 9 left", "0.5 credits used, 0 left, S$40", "S$80, S$40 back",
    # "Cancelled", "Cancelled, S$80", or in its place why (cancelled_words). On a cancelled lesson credit is a sentence of its own, and so is credit that came
    # back: "Cancelled. 1 credit used, 9 left", "S$80. 0.5 credits refunded, 3.5 left". When all of it came back only
    # that is said. The lesson's page has the whole line (call).
    def short
      return [ (cancelled_words.upcase_first if cancelled?), refunded ].compact.join(". ") if all_credit_back?

      parts = monthly? ? [ "paid monthly" ] : [ *old_app&.downcase_first ].presence || short_parts
      cost = [ (cancelled_words if cancelled? || missed_class?), parts.join(", ").presence ].compact.join(credit_minutes ? ". " : ", ").upcase_first
      [ cost.presence, refunded ].compact.join(". ").presence
    end

    # Beside the cost in History, when it isn't the login looking at it who paid: "Paid by Rachel", or "Rachel pays"
    # while it is still owed or to be charged. nil when nothing was paid, and for credit, whose own words name them.
    def other_payer
      return if @subject.payer.nil? || yours? || (credit_minutes && used?)

      unpaid = @subject.unpaid_charge
      owing = unpaid ? !unpaid.paid? : charged.nil? && to_pay? && !free? && still_to_charge?
      if owing then "#{payer_name} pays"
      elsif monthly? || old_app || charged || (unpaid && unpaid.paid_to != UnpaidCharge::NOBODY) then "Paid by #{payer_name}"
      end
    end

    private

    # "cancelled", or what cancelled it when no one did: "Daniel didn't show up", "your payment couldn't be held".
    def cancelled_words
      return "#{coach_name} didn't show up" if missed_class?

      case (@subject.cancellation&.reason if lesson?)
      when "coach_no_show" then "#{coach_name} didn't show up"
      when "failed_hold", "series_cancelled" then not_the_card || "#{yours? ? 'your' : "#{payer_name}'s"} payment couldn't be held"
      else "cancelled"
      end
    end

    # A payment that wasn't held through no fault of the card.
    def not_the_card
      if @subject.cancellation.approval_shut? then "the payment couldn't be approved while HiCoach was closed"
      elsif @subject.cancellation.not_approved? then "#{yours? ? 'you' : payer_name} didn't approve the payment"
      elsif @subject.cancellation.out_of_reach? then "HiCoach couldn't reach the bank"
      end
    end

    def missed_class? = !lesson? && @subject.missed_by_coach?
    def monthly? = !lesson? && @subject.monthly
    # A lesson paid with credit in the old app says the credit, like any other (Joshua, 23 Dec 2026).
    def old_app = (Copy.old_app_paid(@subject) if lesson? && !@subject.reserved_credit_minutes.positive?)

    def short_parts
      parts = [ (used? ? credit_used : Copy.credits(credit_minutes) if credit_minutes), *short_card, to_charge ].compact
      return parts if parts.any?
      return [ "nothing charged" ] if missed_class?
      return [] unless to_pay?

      if free? then [ "free" ]
      elsif still_to_charge? then [ "not charged yet" ]
      else []
      end
    end

    # The lesson took credit alone, and as much came back.
    def all_credit_back? = !monthly? && !old_app && minutes_back && minutes_back == credit_minutes && short_card.empty? && to_charge.nil?

    # What the card paid and what went back to it or is on its way, or what is owed. One that isn't sent yet when the bank
    # has the money may never go, so it isn't said.
    def short_card
      refunds = charged&.card_refunds.to_a + credit_refunds
      going, gone = refunds.reject(&:failed?).partition(&:under_way?)
      going = going.reject { _1.status == "starting" && _1.paid.card_disputes.any?(&:money_taken?) }
      back = by_hand_cents + gone.sum(&:amount_cents) + charged&.card_disputes.to_a.sum { _1.stands_in_cents + (yours? && _1.money_taken? ? _1.amount_cents : 0) }
      on_its_way = going.sum(&:amount_cents)
      went = [ ("#{Copy.money(back)} back" if back.positive?), ("#{Copy.money(on_its_way)} going back" if on_its_way.positive?) ].compact
      charged ? [ Copy.money(charged.charged_cents), *went, *short_owed ] : [ *short_owed, *went ]
    end

    def short_owed
      if unpaid.nil? then []
      elsif !unpaid.paid? then [ "#{Copy.money(unpaid.amount_cents)} to pay" ]
      elsif unpaid.paid_to == UnpaidCharge::NOBODY then [ "nothing to pay" ]
      else [ Copy.money(unpaid.amount_cents) ]
      end
    end

    # Money for the credit the lesson used, because its coach has left (Disagreements::GiveBack).
    def credit_refunds = lesson? ? @subject.disagreement&.card_refunds.to_a : []

    # What somebody at HiCoach had given back at Airwallex before a disagreement was decided, or for a bank's enquiry.
    # A decision keeps which refunds it was about, so the two are never the same money; an older one doesn't, so there one of
    # each counts as the same.
    def by_hand_cents
      decided = @subject.disagreement
      both = [ decided&.by_hand_cents.to_i, charged&.card_disputes.to_a.sum(&:newly_refunded_cents) ]
      decided&.by_hand_refund_ids.present? ? both.sum : both.max
    end

    def lesson? = @subject.is_a?(Lesson)
    def yours? = @subject.payer_id == @user.id
    def payer_name = Copy.first_name(@subject.payer.name)
    def coach_name = Copy.first_name((lesson? ? @subject : @subject.group_class).coach_profile.user.name)
    # Taken, at the lesson's end or before it (Payments::TakenEarly).
    def charged = @charged ||= CardPayment.taken(@subject)

    # A class the month's payment covers: "Paid monthly", or with the coach cancelling it "Paid monthly, S$45 came off a
    # later month", or with HiCoach giving some of it back "Paid monthly, S$20 went back to your card".
    def monthly
      share = @subject.month_share
      back = @subject.disagreement&.refunded_cents.to_i
      return "Paid monthly, #{Copy.money(back)} #{month_went_back([ @subject.disagreement.failed_refund ].compact, @subject.month_payer || @subject.payer)}" if back.positive?
      return "Paid monthly" unless share&.status == "back"

      went = if share.taken_off_id then "came off a later month"
      # Said of each class of the month that went back (ClassMonth#back_words).
      elsif share.refunded_at && (why = CardRefund.not_sent(share.class_month.card_refunds, for_payer: yours?)) then why
      elsif share.refunded_at then "#{share.class_month.refund_verb} back to #{yours? ? 'your' : "#{payer_name}'s"} card"
      else "comes off a later month"
      end
      "Paid monthly, #{Copy.money(share.cents)} #{went}"
    end

    # What became of a month's money that is theirs again. failed: the refunds of it that didn't go through.
    # to: whose card, which for a week the other parent took back is the one who paid the month.
    def month_went_back(failed, to)
      return CardRefund.not_sent(failed, for_payer: to.id == @user.id) if failed.any?(&:waits_for_bank?)
      return "went back to #{to.id == @user.id ? 'your' : "#{Copy.first_name(to.name)}'s"} card" if failed.empty?

      failed.all?(&:settled_by_hand?) ? "was settled another way" : "couldn't be sent back"
    end

    def cancelled? = @subject.status == "cancelled" || (!lesson? && @subject.group_class.status == "cancelled")

    # A lesson or class that went ahead, or a cancellation that is charged.
    def to_pay?
      return @subject.to_pay? unless lesson?

      @subject.status == "cancelled" ? @subject.cancellation&.charged? : true
    end

    # Its price is S$0, or a promo code took all of it.
    def free?
      lesson? && (Cancellations::Rules.free?(@subject) || Lessons::Payment.new(@subject, now: Time.current).nothing_to_pay?)
    end

    # Ended a moment ago, waiting for the coach's answer to a report, or cancelled late a moment ago: the charge comes after.
    def still_to_charge?
      return false unless Payments.on?
      # A place HiCoach decided is charged after all is, by itself, once its class is settled.
      return @subject.group_class.settled_at.nil? || @subject.charged_after_all? unless lesson?

      @subject.status == "confirmed" || @subject.card_payments.any?(&:held?) ||
        (@subject.status == "cancelled" && charged.nil? && Payments::Charge.still_to_charge(id: @subject.id, now: Time.current).any?)
    end

    def charge_to_come? = to_pay? && !(lesson? && Cancellations::Rules.free?(@subject)) && still_to_charge?

    def credit_minutes
      return unless lesson? && to_pay? && @subject.reserved_credit_minutes.positive?

      [ @subject.reserved_credit_minutes, @subject.duration_minutes ].min
    end

    # "Reserved" until the lesson is charged: it is used then.
    def used? = @subject.status != "confirmed"

    def credit_used
      return unless credit_minutes
      return Credits::Said.used(credit_minutes, left: (@subject.credit_left_minutes unless minutes_back), whose: whose) if used?

      "#{Copy.duration(credit_minutes)} of #{"#{whose}'s " if whose}credit reserved"
    end

    # The parent who pays, for the other parent; nil for the one whose credit it is.
    def whose = (payer_name unless yours?)

    # The card's part of a lesson that takes credit and is still to be charged: "S$40 not charged yet".
    def to_charge
      return unless credit_minutes && still_to_charge? && charged.nil? && @subject.unpaid_charge.nil?

      cents = Lessons::Payment.new(@subject, now: Time.current).card_cents
      "#{Copy.money(cents)} not charged yet" if cents.positive?
    end

    # What was charged, then what went back: sent by HiCoach, or taken back by the payer's bank. A refund that failed
    # hasn't gone back.
    def card
      return went_back(credit_refunds) unless charged

      failed = charged.card_refunds.select(&:failed?)
      # What HiCoach refunded at Airwallex instead of one that failed went back too.
      instead = [ failed.reject(&:settled_by_hand?).sum(&:amount_cents), charged.card_disputes.sum(&:stands_in_cents) ].min
      disputed = charged.card_disputes.select(&:money_taken?).sum(&:amount_cents)
      [ "#{Copy.money(charged.charged_cents)} charged to #{yours? ? 'your' : "#{payer_name}'s"} card",
        *went_back(charged.card_refunds + credit_refunds, instead: instead, more: by_hand_cents, within: charged.left_over_payment&.card_refund ? Payments::Chargeback.enquiries_from_held(charged) : 0),
        ("#{Copy.money(disputed)} taken back by the bank" if yours? && disputed.positive?) ]
    end

    # The lesson's own refunds come first in all: instead stands in for those that failed. more: what else went back. within:
    # what of that was from one that failed. Said together once all of it has arrived.
    def went_back(all, instead: 0, more: 0, within: 0)
      failed, refunds = all.partition(&:failed?)
      arrived = refunds.all?(&:done?)
      back, gone = refunds.sum(&:amount_cents), instead + more
      back, gone = back + gone, 0 if arrived
      [ ("#{Copy.money(gone)} went back" if gone.positive?),
        ("#{Copy.money(back)} #{arrived ? 'went' : 'is going'} back" if back.positive?), *not_sent(failed, instead + within) ]
    end

    # What paid for nothing of the money taken, until staff settle it: "HiCoach is asked to settle the other S$20", after
    # what the card paid. Of money that is credit now (Payments::TakenEarly.split) it names no payment: "S$10 taken before
    # the lesson". Only for the one who paid. A lesson that isn't charged says it in its own words (LessonPage#intro).
    def left_over
      return unless lesson? && to_pay? && yours?
      return @left_over if defined?(@left_over)

      open = LeftOverPayment.open.where(card_payment: @subject.card_payments.select { (_1.taken_early_at || _1 == charged) && _1.payer_id == @user.id }).to_a
      # Not what their bank has taken back of it, nor what HiCoach refunded of it for the bank's enquiry.
      cents = open.sum { [ _1.still_cents - _1.gone_cents, 0 ].max }
      what = if open.map(&:card_payment_id) == [ charged&.id ] then Payments::TakenEarly.left_words(cents, open.first.why)
      else "#{Copy.money(cents)} taken before the lesson"
      end
      @left_over = ("HiCoach is asked to settle #{what}" if cents.positive?)
    end

    # What is or was owed. A payment of the card's settled it, unless its money went back (Payments::PlaceMoneyBack).
    def unpaid = (@subject.unpaid_charge if charged.nil? || charged.status == "returned")

    # "S$40 couldn't be sent back", for each reason, less what stands in for those still waiting.
    def not_sent(failed, instead)
      failed.group_by { CardRefund.not_sent([ _1 ], for_payer: yours?) }.filter_map do |why, those|
        sum = those.sum(&:amount_cents)
        unless those.first.settled_by_hand?
          covered = [ sum, instead ].min
          sum -= covered
          instead -= covered
        end
        "#{Copy.money(sum)} #{why}" if sum.positive?
      end
    end

    def owed
      return [] if unpaid.nil?

      amount = Copy.money(unpaid.amount_cents)
      return [ "#{amount} not paid yet" ] unless unpaid.paid?

      case unpaid.paid_to
      when "hicoach" then [ "#{amount} paid to HiCoach" ]
      when "coach" then [ "#{amount} paid to #{coach_name}" ]
      when UnpaidCharge::NOBODY then [ "nothing to pay" ]
      else []
      end
    end

    # Credit given back for this lesson: by the rules for weather, by the coach, by HiCoach, or what it had reserved
    # when it was cancelled free.
    def minutes_back
      return unless lesson?

      @minutes_back ||= (@subject.credit_batches - Payments::TakenEarly.earlier_credit(@subject)).sum(&:minutes) + minutes_returned - kept_with_bank
      @minutes_back.nonzero?
    end

    # Minutes that come back for 4 weeks only once the payer's bank gives their payment back (Packages::Kept).
    def kept_with_bank = kept.sum { Packages::Kept.bank_minutes(_1) }
    def kept = @subject.credit_batches.select { _1.source == Credits::KEPT_SOURCE }

    def minutes_returned
      return 0 unless @subject.cancellation && Credits::Settle.gone_back?(@subject)

      Credits.back_minutes(@subject, on: Credits.today(@subject.cancellation.cancelled_at))
    end

    # The balance goes with the last thing that happened to the lesson's credit.
    def refunded = (Credits::Said.refunded(minutes_back, left: Credits.left_then(@subject, minutes_returned + kept.sum(&:minutes)), whose: whose) if minutes_back)

    # Unless money was taken for it, or may have been (CardPayment.still_checking?), or the old app cancelled it.
    def nothing_charged
      if lesson? && @subject.cancellation&.in_old_app? then nil
      elsif CardPayment.still_checking?(@subject)
        (money_back || CardPayment::STILL_CHECKING).delete_suffix(".")
      elsif !CardPayment.taken_and_settled?(@subject) then "Nothing charged"
      end
    end

    def money_back
      return Payments::PlaceMoneyBack.line([ @subject ], @user) unless lesson?

      Payments::PlaceMoneyBack.lesson_line(@subject, whose: yours? ? "your" : "#{payer_name}'s")
    end

    def nothing_recorded
      if !to_pay? then nothing_charged
      elsif free? then "Free"
      elsif still_to_charge? then "Not charged yet"
      elsif Payments.on? then "Not charged through HiCoach"
      end
    end
  end
end
