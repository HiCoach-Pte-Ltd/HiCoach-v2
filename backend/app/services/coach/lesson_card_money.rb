module Coach
  # What has really happened on the card for a lesson, for the coach's lesson screen while payments
  # are on (spec, "The coach's lesson screen and the card", 9 Dec 2026). Read from the lesson's
  # CardPayments and its UnpaidCharge, not worked out from the 6-day rule.
  #
  # call gives nil while payments are off or nothing is paid by card (the screen then keeps its
  # projection), else:
  # - state: a LessonDetailLines.payment state (:waiting, :open, :to_pay, :held, :taken, :taken_waiting,
  #   :charging, :charged, :unpaid, :paid_to_hicoach, :paid_to_you, :not_charged, :checking).
  # - cents: the amount the line names; nil for a line that names the lesson's price or no amount.
  # - note: a LessonDetailLines.payment_note kind, with at for the ones that name a time and
  #   note_cents for the ones that name an amount of their own; or nil.
  # - over_cents: beside a note about a refund or a dispute, what of the payment HiCoach still settles with the student; or nil.
  class LessonCardMoney
    Money = Struct.new(:state, :cents, :note, :at, :note_cents, :over_cents, keyword_init: true)

    # payment: Lessons::Payment.
    def initialize(lesson, payment, now:)
      @lesson = lesson
      @payment = payment
      @now = now
    end

    # What the student's bank has done with a charged payment since they disputed it (the latest dispute): the note's kind and
    # the amount it names; nil with no dispute, or none that matters any more. Of a lesson, or of a place in a class.
    def self.dispute_note(charged)
      disputes = charged.card_disputes.sort_by(&:opened_at)
      return [ :dispute_won_refunded, disputes.sum(&:taken_cents) ] if disputes.any?(&:stays_off_though_won?)

      # One the bank gave up that took nothing says nothing about what HiCoach refunded for an enquiry before it.
      dispute = disputes.reverse.find { !_1.over? || _1.money_taken? || _1.refunded_cents.positive? || _1.coach_earnings.any? } || disputes.last
      returned = dispute&.coach_earnings&.select { _1.source == "chargeback_returned" }&.max_by(&:earned_at)
      note = if dispute.nil? then nil
      # Refunded in Airwallex's web app: that doesn't come back, also when the bank's own dispute is won.
      elsif dispute.refunded_by_hicoach? then dispute.taken_cents.zero? ? :dispute_refunded_no_more : :dispute_refunded
      elsif dispute.refunded_cents.positive? then dispute.taken_cents.zero? ? :dispute_no_more : :dispute_lost
      elsif dispute.money_taken? && dispute.taken_cents.zero? then :dispute_no_more
      elsif dispute.money_taken? then dispute.over? ? :dispute_lost : :dispute_taken
      elsif returned then (:dispute_returned if charged.card_refunds.none? { _1.created_at > returned.earned_at })
      # What HiCoach decided to give back is off the wallet, though the bank has taken nothing.
      elsif !dispute.over? && (waits = charged.earned_refunds.select { _1.waits_for_bank? && !_1.over_class_cost? }).any? then return [ :back_waits_for_bank, waits.sum(&:amount_cents) ]
      elsif !dispute.over? then :dispute_asked
      end
      [ note, note == :dispute_returned ? returned.amount_cents : dispute.taken_cents ] if note
    end

    def call
      return unless Payments.on? && @payment.card_cents.positive?

      charged = CardPayment.taken(@lesson)
      # What went back because the lesson had nothing to pay was never the coach's (Payments::PlaceMoneyBack).
      return charged_money(charged) if charged && charged.status != "returned"

      case @lesson.status
      when "confirmed" then before_the_end
      when "completed" then after_the_end
      when "cancelled" then cancelled
      when "declined" then Money.new(state: :not_charged)
      when "waiting_for_student" then Money.new(state: :waiting)
      else Money.new(state: :open)
      end
    end

    private

    # While the lesson is still ahead its credit is reserved and not used yet, and not even that before the student confirms.
    def taken_state(charged)
      return :charged unless charged.held? && Lesson::OPEN_STATUSES.include?(@lesson.status)

      @lesson.status == "waiting_for_student" ? :taken_waiting : :taken
    end

    def records = @records ||= @lesson.card_payments.to_a

    # Charged, with what the student's bank has done since if they disputed it (the latest dispute), or else
    # what HiCoach has sent back to the card, also after the bank gave the payment back.
    def charged_money(charged)
      note, cents = self.class.dispute_note(charged)
      state = taken_state(charged)
      return Money.new(state: state, cents: charged.charged_cents, note: note, note_cents: cents, over_cents: over_cents(charged)) if note

      # Taken before the lesson, where it was only to be held (Payments::TakenEarly), or more than was owed after it. What
      # paid for nothing is named until staff have settled it. A distance charge going back to the card is no money of the coach's.
      if charged.earned_refunds.none? && (charged.taken_early_at || charged.left_over_payment)
        over = charged.left_over_payment
        note = if charged.held? then :taken_early
        elsif Credits::Settle.gone_back?(@lesson) then part_back(over, charged)
        elsif over && !over.settled? && over.card_refund_id.nil? then charged.taken_early_at ? :taken_early_over : :taken_over
        end
        return Money.new(state: state, cents: charged.charged_cents, note: note, note_cents: over&.still_cents)
      end

      # A lesson has one refund of what was earned, or two parts of it (CardRefund#list_again). One that failed hasn't gone
      # back, though it is off the coach's wallet. What somebody at HiCoach had given back at Airwallex before the decision
      # counts once nothing else is on its way.
      refunds = charged.earned_refunds
      cents = refunds.sum(&:amount_cents)
      note = if refunds.any?(&:settled_by_hand?) && refunds.none? { _1.failed? && !_1.settled_by_hand? } then :settled_by_hand
      elsif refunds.any?(&:back_by_hand?) then :not_back_by_hand
      elsif refunds.any?(&:failed?) then :not_back
      elsif refunds.any?(&:under_way?) then :going_back
      elsif (cents += @lesson.disagreement&.by_hand_cents.to_i).positive? then :went_back
      end
      Money.new(state: :charged, cents: charged.charged_cents, note: note, note_cents: cents, over_cents: over_cents(charged))
    end

    # Not once the bank has some of it, or HiCoach refunded some for its enquiry: what is then left to settle isn't known before the dispute is over.
    def over_cents(charged)
      over = charged.left_over_payment
      return if over.nil? || over.settled? || over.card_refund_id || charged.held? || Credits::Settle.gone_back?(@lesson)

      over.still_cents if over.gone_cents.zero?
    end

    # What is left over of money that came back as credit goes to the card, or staff settle it. All of it is left over when
    # credit had paid for the lesson and the card only for the distance.
    def part_back(left, charged)
      return :taken_early_back if left.nil?

      none = left.amount_cents == charged.charged_cents
      if left.card_refund_id then none ? :taken_early_to_card : :taken_early_rest_to_card
      elsif left.settled? then none ? :taken_early_not_back_settled : :taken_early_part_back_settled
      else none ? :taken_early_not_back : :taken_early_part_back
      end
    end

    def held = records.find(&:held?)

    # A confirmed lesson: held, waiting for the student's bank, still to be held, or not due yet.
    # A hold for more than the card's part (the payer got credit after it was placed) is named in
    # full, and until the lesson's end the note says what is taken from it.
    def before_the_end
      if held
        more = held.amount_cents > @payment.card_cents && @lesson.ends_at > @now
        return Money.new(state: :held, cents: held.amount_cents, note: (:held_more if more), note_cents: @payment.card_cents)
      end
      return Money.new(state: :open) unless @lesson.starts_at > @now
      if @lesson.lost_hold.nil? && Payments::CardGrace.paid_at_once?(@lesson)
        note = at_once_note
        return Money.new(state: note == :goes_ahead_no_card ? :to_pay : :open, note: note)
      end
      if waits_for_card?
        return Money.new(state: :to_pay, note: :no_card_yet, at: Payments::PlaceHold.deadline(@lesson))
      end
      # Booked before payments were on, by someone who has never saved a card: left as it is.
      return Money.new(state: :to_pay, note: :no_card) if Payments::PlaceHold.left_alone?(@lesson)

      deadline = Payments::PlaceHold.deadline(@lesson)
      if @lesson.lost_hold
        out_of_reach = @lesson.lost_hold.out_of_reach?
        Money.new(state: :open, note: @lesson.lost_hold.waiting? ? (out_of_reach ? :bank_not_reached : :hold_lost) : :teaching_unheld)
      elsif (approval = records.find { _1.status == "needs_action" })
        Money.new(state: :open, note: :needs_approval, at: Payments::PlaceHold.approve_by(@lesson, approval))
      elsif @now >= deadline && records.any? { _1.status == "starting" }
        Money.new(state: :open, note: :bank_still_tried, at: Payments::PlaceHold.last_try(@lesson))
      elsif records.any? { _1.status == "failed" } && Payments::CardGrace.moved_card_failed?(@lesson)
        Money.new(state: :open, note: :declined_for_now, at: deadline)
      elsif Payments::PlaceHold.due?(@lesson, @now)
        Money.new(state: :open, note: :not_held_yet, at: deadline)
      else
        Money.new(state: :open, note: :hold_later, at: @lesson.starts_at - Lessons::Payment::HOLD_DAYS_BEFORE.days)
      end
    end

    # The payer has no card: it is cancelled at the deadline without one (CardHoldsJob). Not a week that is sent to them as a
    # lesson link then.
    def waits_for_card?
      @lesson.lost_hold.nil? && Payments::CardGrace.waits_for_card?(@lesson) && !Series::WeekAsLink.for?(@lesson)
    end

    # A lesson that goes ahead whatever its card does (Payments::CardGrace.paid_at_once?).
    def at_once_note
      if records.any? { _1.status == "needs_action" } then :goes_ahead_approval
      elsif Payments::PlaceHold.card_for(@lesson.payer).nil? then :goes_ahead_no_card
      elsif Payments::CardGrace.declined_payment(@lesson) then :goes_ahead_declined
      else :goes_ahead_unheld
      end
    end

    # A lesson that went ahead, or a cancellation that is charged: unpaid (perhaps with HiCoach
    # having paid the coach), paid outside the app, about to be charged, or never charged through
    # HiCoach.
    def after_the_end
      unpaid = @lesson.unpaid_charge
      if unpaid && !unpaid.paid?
        note = if unpaid.covered? then :unpaid_covered
        elsif unpaid.reason == "needs_approval" then :unpaid_approval
        elsif unpaid.reason == UnpaidCharge::NO_CARD then :unpaid_no_card
        elsif unpaid.reason == UnpaidCharge::MADE_LONGER then :unpaid_rest
        else @lesson.status == "cancelled" ? :unpaid_declined_cancelled : :unpaid_declined
        end
        return Money.new(state: :unpaid, cents: unpaid.amount_cents, note: note)
      end
      return Money.new(state: :not_charged) if unpaid&.paid_to == UnpaidCharge::NOBODY
      if unpaid&.paid_to
        return Money.new(state: unpaid.paid_to == "coach" ? :paid_to_you : :paid_to_hicoach, cents: unpaid.amount_cents)
      end
      if held
        more = held.amount_cents > @payment.card_cents
        return Money.new(state: :charging, cents: held.amount_cents, note: more ? :charging_part : :charging, note_cents: @payment.card_cents)
      end
      # Cancelled late before the holds check had run: the saved card is charged by the next run (CardChargesJob), but none
      # comes while staff have stopped the cards.
      return Money.new(state: :open, note: (:charging unless Paused.cards_stopped?)) if Payments::Charge.still_to_charge(id: @lesson.id, now: @now).any?

      Money.new(state: :not_charged)
    end

    def cancelled
      cancellation = @lesson.cancellation
      return after_the_end if cancellation&.charged?

      # A charge's answer was lost before the report was accepted.
      return Money.new(state: :checking) if cancellation&.reason == "coach_no_show" && CardPayment.still_checking?(@lesson)
      return Money.new(state: :not_charged) unless cancellation&.reason == "failed_hold"

      note = hold_failed(cancellation)
      Money.new(state: !%i[not_approved approval_shut].include?(note) && CardPayment.still_checking?(@lesson) ? :checking : :not_charged, note: note)
    end

    def hold_failed(cancellation)
      return :out_of_reach if cancellation.out_of_reach?
      return :approval_shut if cancellation.approval_shut?
      return :not_approved if cancellation.not_approved?

      Payments::HoldFailed.no_card?(@lesson) ? :hold_no_card : :hold_failed
    end
  end
end
