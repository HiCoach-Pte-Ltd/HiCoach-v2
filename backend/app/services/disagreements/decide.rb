module Disagreements
  # HiCoach's decision on a disagreement (spec, "Weather reports, coach no-show and contests",
  # Joshua, 11 Dec 2026). It ends the disagreement, so the coach's pay for the lesson stops waiting.
  # Both sides are told (lesson_disagreement_decided) and read what was typed for them.
  #
  # choice:
  # - "unchanged": the lesson and its charge stay as they are.
  # - "refunded-60": for the student: that many minutes of the lesson go back (GiveBack).
  # - "charged": for the coach: the lesson went ahead after all, and is charged (ChargeAfterAll).
  #
  # bought_cents: what the page said a package's credit comes back as in money (GiveBack#bought_cents); nil when no page did.
  # by_hand_paid_by: when somebody already gave money of this payment back in Airwallex's web app, who bears it: "coach" (it
  # comes off the wallet, as when HiCoach decides it here) or "hicoach". Staff say it each time (M177).
  #
  # by: staff named to approve payouts, since it settles what a coach is paid.
  #
  # Refused (Admin::Refused): other staff, nothing picked, nothing typed or too much, decided
  # already, an answer or a file sent since the page was opened, a choice the lesson doesn't have (any
  # more), or nobody named for what went back by hand.
  class Decide
    UNCHANGED = "Leave it as it is".freeze
    PAID_BY = %w[coach hicoach].freeze

    # What staff can pick for this disagreement: [ label, choice ]. back: its GiveBack, when the page has it already.
    def self.choices(disagreement, now:, back: GiveBack.for(disagreement.subject, now: now))
      charge = ChargeAfterAll.for(disagreement.subject, now: now)
      [ [ UNCHANGED, "unchanged" ],
        ([ charge.label, "charged" ] if charge.open?),
        *back.choices.map { |minutes, label| [ "Give back #{label}", "refunded-#{minutes}" ] } ].compact
    end

    # What went back at Airwallex without HiCoach: what the page said, and what Airwallex said once it was asked.
    attr_reader :by_hand_cents

    # sent: what both sides had sent when the page was opened (Disagreement#sent).
    def initialize(disagreement, choice:, decision:, by:, now:, by_hand_cents: 0, by_hand_paid_by: nil, bought_cents: nil, sent: nil)
      @by_hand_paid_by = by_hand_paid_by
      @bought_cents = bought_cents
      @sent = sent.presence
      @seen_cents = @by_hand_cents = [ by_hand_cents, 0 ].max
      @disagreement = disagreement
      @outcome, @minutes = choice.to_s.match(/\A(unchanged|charged|refunded)(?:-(\d{1,4}))?\z/)&.captures
      @decision = decision.to_s.strip
      @by = by
      @now = now
    end

    # The Disagreement. Raises Payments::Unavailable when Airwallex is needed and can't be reached;
    # nothing is decided then.
    def call
      raise Admin::Refused, "Only staff named to approve payouts can decide: it settles what a coach is paid." unless StaffMember.approves_payouts?(@by)
      raise Admin::Refused.new("Pick a decision.", field: :choice) unless @outcome
      unless @decision.length.between?(1, Disagreement::MAX_LENGTH)
        raise Admin::Refused.new("Type why, in up to 1,000 characters. The student and the coach both read it.", field: :decision)
      end

      ask_what_went_back unless @disagreement.decided?
      if @by_hand_cents.positive? && PAID_BY.exclude?(@by_hand_paid_by)
        raise Admin::Refused.new("Say who pays the #{Copy.money(@by_hand_cents)} that already went back at Airwallex.", field: :by_hand_paid_by)
      end
      CoachLock.with(@disagreement.subject.coach_profile) do
        @disagreement.with_lock do
          raise Admin::Refused, "That disagreement is decided already." if @disagreement.decided?
          raise Admin::Refused, "Nothing is decided yet. #{GroupClasses::WasHeld::ASK_FIRST}" if waits_for_held?
          raise Admin::Refused, "Nothing is decided yet. More was sent about this #{@disagreement.noun} after you opened this page. Read it, then decide." if @sent && @sent != @disagreement.sent

          @disagreement.update!(outcome: @outcome, decision: @decision, decided_by: @by, decided_at: @now, by_hand_cents: @by_hand_cents)
          carry_out(@disagreement.subject)
          settle_by_hand(@disagreement.subject) if @by_hand_cents.positive?
          Disagreements.tell_decided(@disagreement)
        end
      end
      CardRefundsJob.perform_later if @disagreement.refunded_cents.positive?
      @disagreement
    end

    private

    def waits_for_held?
      place = @disagreement.group_class_place
      place && GroupClasses::WasHeld.waits?(place.group_class.reload)
    end

    # Before staff's choice counts: the amounts they chose from may leave out a refund made in Airwallex's web app.
    # A paid month's payment is for more than this class, so nobody can say whether money given back there was for it: a
    # refund of that month waits for staff then (SendRefund).
    def ask_what_went_back
      subject = @disagreement.subject
      payment = subject.card_payments.find_by(status: "charged") unless subject.is_a?(GroupClassPlace) && subject.monthly
      return @by_hand_cents = 0 unless payment

      sending = Payments::RefundedByHand.still_sending_cents(payment)
      if sending.positive?
        raise Admin::Refused.new("Nothing is decided yet. Airwallex is still sending #{Copy.money(sending)} that somebody gave back there. Try again once it shows as accepted.", field: :choice)
      end

      # Before the amount: one made between the two is then refused, not kept without being counted.
      # Not one staff recorded for a bank's enquiry (Chargeback#record_refund): that is off the coach already.
      @by_hand_ids = Payments::RefundedByHand.ids(payment) - payment.card_disputes.flat_map(&:recorded_refund_ids)
      @by_hand_cents = [ Payments::RefundedByHand.cents(payment) - payment.card_disputes.sum(&:refunded_cents), 0 ].max
      return if @by_hand_cents == @seen_cents

      if @by_hand_cents.positive?
        next_step = @outcome == "unchanged" ? "Say who pays it." : "Choose again: only the rest is sent."
        raise Admin::Refused.new("Nothing is decided yet. #{Copy.money(@by_hand_cents)} of this payment already went back at Airwallex. #{next_step}", field: :choice)
      end
      raise Admin::Refused.new("Nothing is decided yet. What went back at Airwallex has changed. Choose again.", field: :choice)
    end

    def carry_out(lesson)
      case @outcome
      when "refunded"
        back = GiveBack.for(lesson, now: @now, by_hand_cents: @by_hand_cents)
        refuse_old_page(back)
        back.call(@disagreement, @minutes.to_i, by: @by)
      when "charged" then ChargeAfterAll.for(lesson, now: @now).call(@disagreement)
      end
    end

    # The coach was switched off or on, or the bank asked about the package, since staff opened the page: then money goes
    # back where they read credit, or the other way round.
    def refuse_old_page(back)
      return if @bought_cents.nil? || @bought_cents == back.bought_cents

      raise Admin::Refused.new("Nothing is decided yet. What goes back for the package's credit has changed. Choose again.", field: :choice)
    end

    # What the student's bank took counts too: a dispute that is open or lost then takes that much less, so the coach gives
    # back the same whichever came first, and never more than the payment.
    def settle_by_hand(lesson)
      @disagreement.update!(by_hand_refund_ids: @by_hand_ids)
      return @disagreement.update!(by_hand_coach_cents: 0) unless @by_hand_paid_by == "coach"

      payment = lesson.card_payments.find_by!(status: "charged")
      cents = @by_hand_cents.clamp(0, [ payment.earned_from_cents - payment.earned_refunds.sum(&:amount_cents), 0 ].max)
      @disagreement.update!(by_hand_coach_cents: cents)
      Payments::Chargeback.settle_again(payment, now: @now)
      GiveBack.take_off_wallet(lesson, cents, now: @now) if cents.positive?
    end
  end
end
