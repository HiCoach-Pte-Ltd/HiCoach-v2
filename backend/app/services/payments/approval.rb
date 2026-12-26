module Payments
  # The student pays for a lesson while they are there, so their bank can approve the payment with
  # them (3-D Secure; spec, "Approving a payment with the bank", 9 Dec 2026). A hold HiCoach asks for
  # with the student absent can come back wanting that approval, which only the student can give.
  #
  # The approval is a fresh payment for the lesson that Airwallex's own form completes in the
  # browser: the student picks their card there and answers their bank. HiCoach then asks Airwallex
  # whether the amount is held, never trusting the browser.
  #
  # reason says what there is to approve for this login, or nil:
  # - :hold    a confirmed lesson within 6 days of starting that has no hold yet;
  # - :link    a lesson link the login may confirm: the hold a lesson link needs before it confirms;
  # - :booking a booking the login asked for within 6 days of starting, waiting for the coach, whose
  #            hold the bank wanted to approve when it was asked for (Requests::Book);
  # - :unpaid  a lesson that went ahead, or a late cancellation, that is still unpaid, which the
  #            approval pays.
  class Approval
    include PageBand

    # start found that the bank had approved the earlier payment already: nothing is left to approve, and the message says
    # what was held or paid. payment: the one that is used.
    class Approved < ::Requests::Refused
      attr_reader :payment

      def initialize(payment, message)
        super("nothing_to_approve", message)
        @payment = payment
      end
    end

    attr_reader :lesson

    # The Approvals for what this login has booked, or asked for, whose hold their bank wants to approve now,
    # soonest first. A lesson link isn't one: it is approved on the way to confirming it.
    def self.waiting(user, now:)
      Lesson.where(payer: user, status: %w[waiting_for_coach confirmed], id: CardPayment.where(status: "needs_action").select(:lesson_id))
            .includes(:sport, :learner, coach_profile: :user).order(:starts_at)
            .map { new(_1, user, now: now) }.select(&:reason)
    end

    # The Approvals for their lessons whose hold was lost close to the lesson (LostHold) and isn't placed again,
    # soonest first. Not while Airwallex can't be reached: there is nothing they can fix.
    def self.to_fix(user, now:)
      Lesson.where(payer: user, status: "confirmed", starts_at: now.., id: LostHold.select(:lesson_id))
            .includes(:sport, :learner, :lost_hold, :card_payments, coach_profile: :user).order(:starts_at)
            .select { _1.lost_hold.unresolved?(now) && !_1.lost_hold.out_of_reach? }.map { new(_1, user, now: now) }.select(&:reason)
    end

    def initialize(lesson, user, now:)
      @lesson = lesson
      @user = user
      @now = now
    end

    # What the page says is being paid for: ClassApproval's is a class and a student's place in it.
    def noun = "lesson"
    def occasion = @lesson
    def learner_name = (@lesson.learner.name if @lesson.payer_id)

    # Whether this login pays for the lesson, or may confirm its lesson link.
    def allowed? = !@user.nil? && (mine? || !link.nil?)

    # For someone who was paying to accept a lesson link when it closed, most often because somebody else accepted it while
    # they were at their bank: trying again can't help. With what became of money their bank took instead of holding it.
    # nil for anyone else: the payment isn't there for them.
    def link_closed_line
      return if @user.nil? || allowed? || !(@lesson.lesson_link || @lesson.recurring_series&.lesson_link)

      theirs = @lesson.card_payments.where(payer: @user).order(:created_at).to_a
      return if theirs.empty?

      credited = theirs.reverse.find { _1.status == "credited" }
      [ Copy.refusal("link_closed"), (TakenEarly.came_back_line(credited) if credited) ].compact.join(" ")
    end

    def reason
      return @reason if defined?(@reason)

      @reason = find_reason
    end

    def amount_cents = @amount_cents ||= Lessons::Payment.new(@lesson, now: @now, confirming: @user).card_cents

    # A confirmed lesson whose hold is waiting for the student's bank: approve by this time or the
    # lesson is cancelled (PlaceHold.deadline). Nil otherwise, and for a lesson that goes ahead anyway.
    def approve_by
      PlaceHold.approve_by(@lesson, @lesson.card_payments.find_by!(status: "needs_action")) if bank_waiting? && !paid_at_once?
    end

    # A confirmed lesson whose hold is waiting for the student's bank.
    def bank_waiting? = reason == :hold && !hold_lost? && @lesson.card_payments.exists?(status: "needs_action")

    # A lesson that is never cancelled for its card (CardGrace.paid_at_once).
    def paid_at_once? = CardGrace.paid_at_once?(@lesson)

    # The lesson's hold was lost close to it, and paying here holds the money again (LostHold).
    def hold_lost? = reason == :hold && @lesson.lost_hold.present?

    # The page's words, so the view works none out.
    def title = hold_lost? ? "Fix your payment" : "Approve your payment"
    def when_line = Copy.day_time(occasion.starts_at)
    def button_label = hold_lost? ? "Enter card details" : "Approve with your bank"

    # In place of the payment. Its money can have been taken all the same (LeftOverPayment.taken_for).
    def nothing_line = taken_line || super

    def money_line
      money = Copy.money(amount_cents)
      if reason == :unpaid
        "This #{noun} isn't paid for yet. Pay for it here, and your bank can approve the payment with you. #{money} is taken from your card."
      elsif hold_lost?
        "We can't hold the payment for this lesson any more. Use a different card here, or try yours again. " \
          "#{money} is held, not taken. It is charged when the lesson ends."
      else
        rest = if noun == "class"
          "It is the most this place can cost. When the class ends you pay the price for the number of students in it, " \
            "and the rest goes back to your card."
        else
          "It is charged when the lesson ends."
        end
        "Your bank wants you to approve this payment. Once you have, #{money} is held on your card, not taken. #{rest}"
      end
    end

    def deadline_line
      return unless approve_by

      "Approve it by #{Copy.day_time(approve_by)}, or the #{noun == "class" ? "place is given up" : "lesson is cancelled"}."
    end

    def gone_line = ("This lesson is cancelled." if @lesson.status == "cancelled")

    # For Home: which payment waits for the bank, and until when; or whose hold was lost, and what can happen.
    def home_line
      return lost_home_line if hold_lost?

      money = "Your bank wants you to approve the payment for #{whose} #{noun} on #{when_line}."
      return "#{money} #{deadline_line}" if deadline_line
      return "#{money} Approve it now, so the lesson can go ahead when #{Copy.first_name(coach_name)} accepts." if reason == :booking

      "#{money} Approve it now."
    end

    # What was taken for a lesson or class still unpaid, nil when the amount is only held. payment: what finish
    # returned.
    def paid_cents(payment) = (payment.reload.charged_cents if @lesson.unpaid_charge&.reload&.paid?)

    # After the bank approved a hold: "Payment for Sun 27 Dec, 9:00 am approved. S$80 is held on your card, not taken."
    # Taken where it was only to be held, it says that. Cancelled or declined while the form was open, the hold is let go
    # (CardHoldsJob, ClassPaymentsJob), and so is one for a lesson that moved more than 6 days ahead meanwhile.
    def approved_line(payment)
      if payment.reload.taken_early_at && payment.held? && @lesson.reload.status == "waiting_for_student"
        return "Payment for #{when_line} approved. #{TakenEarly.taken_line(payment)} It pays for this lesson once you accept."
      end
      return "Payment for #{when_line} approved. #{TakenEarly.paid_line(@lesson)}" if payment.taken_early_at && payment.held?
      if payment.status == "credited"
        return [ "Payment for #{when_line} approved. #{TakenEarly.credited_line(payment)}", (PromoCodes::Uses.kept_line(@lesson) if called_off?) ].compact.join(" ")
      end

      money = Copy.money(payment.amount_cents)
      return "#{whose.upcase_first} #{noun} on #{when_line} isn't going ahead, so the #{money} your bank approved isn't taken. The hold on your card is let go within a few minutes." if called_off?
      if (held_again_at = occasion.starts_at - Lessons::Payment::HOLD_DAYS_BEFORE.days) > @now
        return "#{whose.upcase_first} #{noun} moved to #{when_line}, so the #{money} your bank approved isn't taken now. " \
          "The hold on your card is let go within a few minutes, and the payment is held again on #{Copy.day(held_again_at)}."
      end

      # A lesson link still has to be accepted: that press uses this hold, and without it the hold is let go (CardHoldsJob).
      [ "Payment for #{when_line} approved. #{money} is held on your card, not taken.",
        ("Nothing is booked until you accept." if @lesson.status == "waiting_for_student") ].compact.join(" ")
    end

    # Another lesson of theirs the bank wants to approve as well: lessons asked for together each have a payment
    # of their own. Nil after a lesson link's, which goes back to be confirmed.
    def next_lesson
      self.class.waiting(@user, now: @now).first&.lesson if %w[waiting_for_coach confirmed].include?(@lesson.status)
    end

    # What Airwallex's form in the browser needs. An earlier payment for the lesson that is still
    # waiting is let go first, so the price is never asked for twice. Airwallex is asked about it before that: one the
    # bank has approved, though its message hasn't come yet, is used (Approved). When its money was taken and nobody has told HiCoach
    # yet, only what is left to pay is asked for, and nothing when nothing is left. Raises Requests::Refused
    # (nothing_to_approve, amount_changed, card_needed, card_hold_unavailable) or Unavailable.
    def start(shown_cents: nil)
      not_waiting("nothing_to_approve") unless reason
      check_shown!(shown_cents)
      use_approved
      card = @user.payment_cards.active.first
      refuse("card_needed") unless card && @user.airwallex_customer_id

      @lesson.card_payments.open.find_each { ReleaseHold.new(_1, now: @now, keep_held: true, set_aside: true).call }
      refuse("nothing_to_approve") if @lesson.card_payments.exists?(status: "held")
      Unpaid.use_money_taken(@lesson.unpaid_charge, now: @now) if reason == :unpaid
      # Letting go of one whose money the bank had taken can have paid it, or money taken before.
      if @lesson.card_payments.exists?(status: "charged")
        raise ::Requests::Refused.new("nothing_to_approve", "Your payment went through: this #{noun} is paid.")
      end
      # One that couldn't be let go had its money taken (ReleaseHold), so there can be less to pay by now, or nothing.
      again = self.class.new(@lesson.reload, @user, now: @now)
      not_waiting("nothing_to_approve") unless again.reason
      check_shown!(shown_cents, cents = again.amount_cents)
      payment = CardPayment.create!(payer: @user, payment_card: card, status: "needs_action", amount_cents: cents, approval_opened_at: @now, **paid_for)
      setup = Payments.gateway.start_payment(customer_id: @user.airwallex_customer_id, amount_cents: cents,
                                             order_id: "#{noun}-#{payment.id}")
      # Let go while Airwallex made it, when it had nothing there to cancel (somebody else accepted the same lesson link, or
      # the button was pressed again). Its screen never opens: money taken for it would pay for nothing.
      open = payment.with_lock { payment.update!(intent_id: setup.intent_id) && payment.status == "needs_action" }
      unless open
        Payments.gateway.release(setup.intent_id)
        refuse("card_hold_unavailable")
      end
      { intent_id: setup.intent_id, client_secret: setup.client_secret, currency: CURRENCY, env: Payments.gateway.env,
        customer_id: @user.airwallex_customer_id }
    rescue ActiveRecord::RecordNotUnique
      # Another payment for the lesson started a moment ago.
      refuse("card_hold_unavailable")
    end

    # The form says the bank approved: Airwallex is asked, and the hold recorded. An unpaid lesson is
    # paid from it at once. Returns the CardPayment, another one when that paid meanwhile. Raises Requests::Refused
    # (payment_not_approved, payment_let_go, or card_not_singapore when the card used wasn't issued in Singapore) or Unavailable.
    def finish(intent_id)
      payment = @lesson.card_payments.find_by(intent_id: intent_id.to_s, payer: @user) if intent_id.present?
      refuse("payment_not_approved") unless payment

      Sync.new(payment, now: @now).call
      refuse(Sync::NOT_SINGAPORE) if payment.failure_code == Sync::NOT_SINGAPORE
      approved = %w[held charged credited].include?(payment.status)
      owed = @lesson.unpaid_charge
      Unpaid.settle(owed, now: @now) if approved && owed && !owed.paid?
      return paid_elsewhere(payment) if owed && payment.reload.status == "released"

      not_waiting("payment_not_approved") unless approved
      payment
    end

    private

    # Pay now, pressed on another screen meanwhile, let this payment go and started its own (Unpaid.settle): that one when
    # it has paid what is owed. Until it has its answer, or for the moment before it is on record, nobody can say.
    def paid_elsewhere(payment)
      others = @lesson.card_payments.where(payer: @user).where.not(id: payment.id)
      paid = others.find_by(status: "charged") if @lesson.unpaid_charge.reload.paid?
      return paid if paid && taken_line.nil?

      since = others.where(created_at: payment.settled_at..).order(:created_at).last
      unsure = since ? %w[starting held charged].include?(since.status) : payment.settled_at > @now - 1.minute
      not_waiting(unsure ? "payment_let_go" : "payment_not_approved")
    end

    # Let go, an approved payment would leave nothing held once the student closed the new form. One whose money pays for
    # only part of the lesson leaves the rest to approve. A hold for less than the lesson costs by now can't pay for it,
    # and their card would be asked for the new price without them: it is let go, and they approve that price.
    def use_approved
      @lesson.card_payments.open.where(payer: @user).find_each do |payment|
        next if payment.amount_cents < amount_cents

        Sync.new(payment, now: @now).call
        next unless %w[held charged credited].include?(payment.status) && self.class.new(@lesson.reload, @user, now: @now).reason.nil?

        finish(payment.intent_id)
        paid = paid_cents(payment)
        raise Approved.new(payment, paid ? ::Student::CardPage.paid_line(paid) : approved_line(payment))
      end
    end

    def lost_home_line
      "We can't hold the payment for #{whose} #{noun} on #{when_line} any more. #{@lesson.lost_hold.next_step(Copy.first_name(coach_name))}"
    end

    # "your", or "Chloe's" for a child, as the notices say it.
    def whose = @lesson.learner.user_id == @user.id ? "your" : "#{Family.first_name(@lesson.learner.name, @user)}'s"

    def called_off? = %w[cancelled declined].include?(@lesson.reload.status) && !@lesson.cancellation&.charged?
    def mine? = @lesson.payer_id == @user.id
    def paid_for = { lesson: @lesson, surcharge_cents: Lessons::Payment.new(@lesson, now: @now, confirming: @user).surcharge_cents }

    # The lesson link this login may confirm, when this is the lesson it books.
    def link
      return @link if defined?(@link)

      found = @lesson.lesson_link || @lesson.recurring_series&.lesson_link
      usable = found && found.first_lesson == @lesson && LessonLinks::Page.open?(found, @lesson, @now) &&
               LessonLinks::Page.for_user?(found, @lesson, @user)
      @link = usable ? found : nil
    end

    def find_reason
      return nil unless Payments.on? && @user && amount_cents.positive?
      return nil if @lesson.card_payments.exists?(status: %w[held charged])

      case @lesson.status
      when "confirmed" then :hold if mine? && PlaceHold.due?(@lesson, @now)
      when "completed", "cancelled" then :unpaid if mine? && @lesson.unpaid_charge && !@lesson.unpaid_charge.paid?
      when "waiting_for_student" then :link if link && PlaceHold.due?(@lesson, @now, confirming: @user)
      when "waiting_for_coach" then :booking if mine? && PlaceHold.due?(@lesson, @now)
      end
    end

    # Nothing to approve, or the bank didn't; or its money was taken and paid for nothing.
    def not_waiting(code)
      line = taken_line or refuse(code)

      raise ::Requests::Refused.new("money_taken", line)
    end

    def taken_line
      taken = LeftOverPayment.open.taken_for(@lesson)
      return if taken.nil? || owed_beside?(taken)

      # What is owed was to be paid, and had been paid another way by then.
      [ "#{Copy.money(taken.amount_cents)} was taken from your card for this #{noun}.", ("It was only meant to be held." unless @lesson.unpaid_charge),
        "HiCoach is sorting it out, so there is nothing to approve here." ].compact.join(" ")
    end

    # Money the student disputes with their bank doesn't pay what is owed (Sync), so that is still theirs to approve.
    def owed_beside?(taken) = @lesson.unpaid_charge && !@lesson.unpaid_charge.paid? && taken.card_payment.with_the_bank?

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
