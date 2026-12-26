module Admin
  # The money a lesson's admin page shows (roadmap, 16 Dec 2026): what the records already hold, in
  # words. Nothing is worked out here: owed, held and charged are the card payment's and the unpaid
  # charge's own amounts, credit is what the lesson reserved and the credit batches given back for it,
  # a refund is each CardRefund with where it stands, and the coach's earnings are the coach's wallet
  # rows for this lesson, added up when there is more than one.
  class LessonMoney
    # at: when it happened, and by: the staff member who did it, where the records say. word: what happened then,
    # when the line itself doesn't say ("since", "decided").
    Line = Data.define(:label, :value, :at, :by, :word) do
      def initialize(label:, value:, at: nil, by: nil, word: nil) = super
    end

    EARNING_LABELS = {
      "lesson_charge" => "Coach's earning", "cancellation_charge" => "Coach's earning for the late cancellation",
      "package_credit_used" => "Coach's earning from the package", "class_charge" => "Coach's earning",
      "class_month" => "Coach's earning from the month's payment", "refund" => "Off the coach after HiCoach's decision",
      "refund_made_up" => "Paid to the coach by HiCoach: too much went back",
      "chargeback" => "Taken from the coach for a disputed payment", "chargeback_returned" => "Returned to the coach after a dispute",
      "promo_code" => "Paid to the coach by HiCoach for its promo code",
      "promo_code_returned" => "Taken back from the coach for the promo code: credit paid the lesson"
    }.freeze

    # How an unpaid charge stopped being owed (UnpaidCharge#paid_to); a charge paid by card has no
    # line of its own, the card's charge says it.
    SETTLED = {
      "hicoach" => "paid to HiCoach outside the app", "coach" => "paid to the coach outside the app",
      UnpaidCharge::NOBODY => "let go when HiCoach decided a disagreement", UnpaidCharge::CREDIT => "paid with a renewed package's credit"
    }.freeze

    IN_OLD_APP = "Cancelled in the old app: look there for its payment".freeze
    HANDLED_IN_OLD_APP = "Given back in the old app, or still to be: look there for its payment".freeze

    def initialize(lesson)
      @lesson = lesson
    end

    # Lines in the order staff read them; empty when no money is recorded for the lesson.
    def lines = [ *payer_lines, *declined, *left_over, *disputes, *earnings ]

    # Only what the payer paid, owes and got back: for a page the bank reads, where the coach's wallet has no place.
    def payer_lines
      [ *old_app, *promo, *to_give_back, *owed, *waiting, *held, *hold_lost, *charged, *credit, *at_airwallex, *refunds, *credit_back ]
    end

    # What somebody at HiCoach gave back in Airwallex's web app, which no CardRefund says: before staff decided a
    # disagreement, and for a bank's enquiry that HiCoach accepted.
    def at_airwallex
      before = @lesson.disagreement&.by_hand_cents.to_i
      asked = @lesson.card_payments.flat_map(&:card_disputes).select { _1.refunded_cents.positive? }.sort_by { _1.refund_recorded_at.to_i }
      [ (Line.new("Given back at Airwallex", "#{Copy.money(before)}, before HiCoach's decision") if before.positive?),
        *asked.map { Line.new(label: "Given back at Airwallex", value: "#{Copy.money(_1.refunded_cents)}, for the bank's enquiry", at: _1.refund_recorded_at, word: "recorded") } ].compact
    end

    private

    # A lesson moved from the old app has no payment records here: whether the old app was paid for it, or where to look.
    def old_app
      paid = Copy.old_app_paid(@lesson) || (IN_OLD_APP if @lesson.cancellation&.in_old_app?) || (HANDLED_IN_OLD_APP if @lesson.money_unclear_in_old_app?)
      Line.new("Payment", paid) if paid
    end

    # "HALF10, the coach's own: S$40 off S$80", as the student's page says it: why less than the price was charged, or nothing.
    def promo
      return if @lesson.promo_code.nil? || @lesson.status == "declined" || (@lesson.status == "cancelled" && !@lesson.cancellation&.charged?)

      off = Lessons::Payment.new(@lesson, now: Time.current).promo_off_in_all_cents
      whose = @lesson.promo_code.hicoach? ? "HiCoach's" : "the coach's own"
      Line.new("Promo code", "#{@lesson.promo_code.code}, #{whose}: #{Copy.money(off)} off #{Copy.money(@lesson.price_cents)}") if off.positive?
    end

    # The old app took the money for a lesson that was then cancelled free, or declined. Its price here is worked out from what the old app asked;
    # once staff mark it, the amount is what they typed.
    def to_give_back
      if (given = @lesson.old_app_refunds.standing.first)
        # Staff can decide that the coach was there after all (Disagreements::ChargeAfterAll).
        why = %w[cancelled declined].include?(@lesson.status) ? Reasons.called_off(@lesson) : "then the lesson was put on again, and nobody pays for it"
        return Line.new("Given back by hand, in Stripe", "#{Copy.money(given.amount_cents)}: #{why}", given.given_back_at, given.given_back_by.name)
      end
      return unless Lesson.old_app_to_give_back.exists?(@lesson.id)

      Line.new("To give back by hand, in Stripe", "#{Copy.money(@lesson.price_cents)}: #{Reasons.called_off(@lesson)}")
    end

    def owed
      charge = @lesson.unpaid_charge
      return unless charge

      let_go = ", after #{Copy.money(charge.lesson.let_go_cents)} was #{SETTLED[UnpaidCharge::NOBODY]}" if charge.lesson&.let_go_cents.to_i.positive?
      cents = "#{Copy.money(charge.amount_cents)} (#{Reasons.unpaid(charge)})#{let_go}"
      if !charge.paid?
        return Line.new(label: "Owed", value: cents, at: charge.created_at, word: "since") unless charge.covered?

        Line.new("Owed", "#{cents}, HiCoach paid the coach meanwhile", charge.covered_at, charge.covered_by&.name)
      elsif SETTLED.key?(charge.paid_to)
        Line.new("Was owed", "#{cents}, #{SETTLED.fetch(charge.paid_to)}", charge.paid_at, charge.marked_paid_by&.name)
      end
    end

    def waiting
      payment = @lesson.card_payments.find { _1.status == "needs_action" && _1.left_over_payment.nil? }
      Line.new("Waiting for the bank's approval", Copy.money(payment.amount_cents)) if payment
    end

    def held
      payment = @lesson.card_payments.find(&:held?)
      return unless payment
      return Line.new("Taken from the card#{" before the #{payment.noun}" if payment.taken_before_it?}", Copy.money(payment.charged_cents), payment.taken_early_at) if payment.taken_early_at

      Line.new("Held on the card", Copy.money(payment.amount_cents), payment.held_at)
    end

    # For a lesson that is still on: the last try on the card that got an answer, when that was no, and by when the lesson
    # needs another card if it is cancelled without one. Not among the payer's lines: a bank reads those.
    def declined
      payment = @lesson.card_payments.reject { _1.status == "starting" }.max_by(&:created_at)
      return unless payment&.status == "failed" && @lesson.status == "confirmed" && @lesson.unpaid_charge.nil? && payment.left_over_payment.nil?

      now = Time.current
      return unless Lessons::Payment.new(@lesson, now: now).card_cents.positive?

      by = Payments::CardGrace.needs_card_by(@lesson, now)
      [ Line.new("The card didn't go through", "#{Copy.money(payment.amount_cents)}#{Reasons.airwallex_says(payment.failure_code)}", payment.settled_at),
        (Line.new("Another card is needed", "by #{Copy.day_time(by)}, or the lesson is cancelled") if by) ].compact
    end

    # Lost close to a lesson that is still to come (LostHold): both sides read it in the app.
    def hold_lost
      lost = @lesson.lost_hold
      return unless lost&.unresolved?(Time.current)

      answer = lost.waiting? ? "The coach hasn't said yet whether to teach it" : "The coach teaches it, and the card is tried again when it ends"
      Line.new(label: "Can't be held on the card", value: "#{Copy.money(lost.card_payment.amount_cents)}. #{answer}", at: lost.card_payment.settled_at,
               word: "since")
    end

    def charged
      payment = CardPayment.taken(@lesson)
      return if payment.nil? || payment.held? # held says it

      Line.new(payment.taken_before_it? ? "Taken from the card before the #{payment.noun}" : "Charged to the card",
               Copy.money(payment.charged_cents), payment.taken_early_at || payment.settled_at)
    end

    # Held while the lesson is booked; used once it has been taught or cancelled late; back with the student once it
    # is cancelled free or declined, though the lesson keeps its number (Credits::Settle).
    def credit
      minutes = @lesson.reserved_credit_minutes
      return unless minutes.positive?

      label = if Credits::Settle::BOOKED.include?(@lesson.status) then "Credit held"
      elsif Credits::Settle.gone_back?(@lesson) then "Credit held, then given back"
      else "Paid with credit"
      end
      Line.new(label, [ Copy.duration(minutes), from_old_app ].compact.join(", "))
    end

    # Why a coach has no earning for it: moved credit adds nothing to the wallet.
    def from_old_app
      moved = @lesson.credit_uses.map { _1.credit_batch.source == "moved" }
      return if moved.none?

      moved.all? ? "from the old app" : "partly from the old app"
    end

    def refunds
      # A class place has no disagreement.
      packages = @lesson.disagreement&.card_refunds if @lesson.is_a?(Lesson)
      [ *@lesson.card_payments.flat_map(&:card_refunds), *packages ].sort_by(&:created_at).map do |refund|
        Line.new(label: refund.label, value: "#{Copy.money(refund.amount_cents)}, #{refund.standing}", at: refund.created_at, word: "decided")
      end
    end

    def credit_back
      minutes = CreditBatch.where(lesson_id: @lesson.id).sum(:minutes)
      Line.new("Given back as credit", Copy.duration(minutes)) if minutes.positive?
    end

    # What was taken for this lesson and paid for nothing: it waits on the Unpaid page until staff have settled it.
    # Not among the payer's lines: it is between HiCoach and the student.
    def left_over
      @lesson.card_payments.filter_map(&:left_over_payment).map do |left|
        value = "#{Copy.money(left.settled? ? left.amount_cents : left.still_cents)}: #{left.why}"
        next Line.new("Left over, settled", value, left.settled_at, left.settled_by&.name) if left.settled?
        next Line.new("Left over, goes back to the card", value, left.created_at) if left.card_refund_id

        Line.new("Left over, to settle on the Unpaid page", value, left.created_at)
      end
    end

    # Not among the payer's lines: a dispute's evidence page says it itself, above the lesson's money.
    def disputes
      @lesson.card_payments.flat_map(&:card_disputes).sort_by(&:opened_at).map do |dispute|
        Line.new(label: "Disputed with their bank", value: "#{Copy.money(dispute.amount_cents)}. #{dispute.standing}", at: dispute.opened_at, word: "since")
      end
    end

    def earned = CoachEarning.where(lesson: @lesson).to_a

    # A lesson cancelled for weather is charged too, and isn't anyone's late cancellation.
    # Credit can come from a card payment taken early, with no package behind it: "from credit", as the coach's wallet says.
    def earning_label(earning)
      source = earning.source
      return "Coach's earning for the lesson cancelled for weather" if source == "cancellation_charge" && @lesson.cancellation&.reason == "weather"
      # HiCoach won back what the bank had taken, and pays itself what went back at Airwallex (Payments::Chargeback).
      return "Back to the coach: HiCoach pays it" if source == "refund" && earning.amount_cents.positive?
      return "Coach's earning from credit" if source == "package_credit_used" && earning.package_purchase&.package? == false

      EARNING_LABELS.fetch(source, source.tr("_", " ").capitalize)
    end

    def earnings
      rows = earned.sort_by { [ _1.earned_at, _1.id ] }
      lines = rows.map { Line.new(earning_label(_1), Copy.signed_money(_1.amount_cents), _1.earned_at) }
      lines << Line.new("Coach's earning in all", Copy.signed_money(rows.sum(&:amount_cents))) if rows.size > 1
      lines
    end
  end
end
