module Payments
  # Asks Airwallex to send a CardRefund back to the card, and later what came of it. Airwallex is
  # first asked whether it already has one for this request_id (an earlier try whose answer was
  # lost), so money never goes back twice. Raises Unavailable when Airwallex can't be reached, or says that the
  # request_id was used before though its list doesn't show the refund yet: the refund stays as it is and
  # CardRefundsJob tries again. One whose payment the student's bank has isn't sent
  # (Chargeback.why_no_refund): it fails, so that staff see it.
  class SendRefund
    DISPUTED = "The payment was disputed with the bank before the refund was sent".freeze
    NOTE_LENGTH = 500

    # Sends a refund that failed once more. Raises Admin::Refused. One Airwallex never gave us keeps its request_id: it can
    # have been made and its answer lost, and Airwallex refuses the same number twice, so it can't be paid a second time.
    def self.again!(refund, by:)
      waiting(refund, by) do
        if (why = Chargeback.why_no_refund(refund)) then raise Admin::Refused, why end

        if refund.airwallex_id
          refund.assign_attributes(earlier_ids: refund.earlier_ids + [ refund.airwallex_id, refund.request_id ], request_id: SecureRandom.uuid, airwallex_id: nil)
        end
        refund.update!(status: "starting", airwallex_status: nil, failure_reason: nil)
      end
      CardRefundsJob.perform_later
      refund
    end

    # Staff settled a refund that failed another way: it is never sent from here again, and leaves the count. It moves no
    # money. note: what they checked at Airwallex. hicoach_paid_cents: how much of it the student got from HiCoach. The
    # bank's money covers the rest, or all of it (0). What they owe for the lesson when the bank has the whole payment hangs on it
    # (Packages::Chargeback). One Airwallex never gave us can have been made and its answer lost, so
    # Airwallex is asked once more first, half an hour after it failed at the earliest: the student would get the money
    # twice. seen: what the page said of the student's bank when it was opened (Chargeback.why_no_refund, "" for nothing). Once
    # that has changed, the refund can be the student's after all, so nothing is marked. Raises Admin::Refused.
    def self.by_hand!(refund, note:, hicoach_paid_cents:, by:, now:, seen: nil)
      raise Admin::Refused.new("Write what you checked at Airwallex and how it was settled.", field: :note) if note.blank?
      raise Admin::Refused.new("Keep it to #{NOTE_LENGTH} characters.", field: :note) if note.length > NOTE_LENGTH
      raise Admin::Refused, "Say whether #{refund.paid.payer.name} got this money from HiCoach." if hicoach_paid_cents.nil?
      unless hicoach_paid_cents.between?(0, refund.amount_cents)
        raise Admin::Refused, "HiCoach can't have paid more of this than #{Copy.money(refund.amount_cents)}. Nothing was marked."
      end

      to_settle(refund, by, seen) do
        next if hicoach_paid_cents == refund.amount_cents || Chargeback.disputes_of(refund.paid).any?(&:money_taken?)

        had = Chargeback.enquiry_paid_cents(refund)
        raise Admin::Refused, "The bank gave nothing of this payment back, so its money can't cover any of this. Nothing was marked." if had.zero?
        if hicoach_paid_cents < refund.amount_cents - had
          raise Admin::Refused, "HiCoach's refund for the bank's enquiry covers only #{Copy.money(had)} of this, so #{Copy.money(refund.amount_cents - had)} was still to pay. Nothing was marked."
        end
      end
      ask_once_more!(refund, now) if refund.airwallex_id.nil?
      to_settle(refund, by, seen) { refund.update!(settled_by: by, settled_at: now, settled_note: note, hicoach_paid_cents: hicoach_paid_cents) }
      new(refund).follow_up
      RefundedByHand.count_settled(refund)
      refund
    end

    def self.to_settle(refund, by, seen)
      waiting(refund, by) do
        why = Chargeback.why_no_refund(refund)
        raise Admin::Refused, why unless Chargeback.can_settle?(refund)
        unless seen.nil? || seen == why.to_s
          raise Admin::Refused, "What this page says about the #{Copy.money(refund.amount_cents)} has changed since you opened it, so nothing was marked. Read it again below."
        end

        yield
      end
    end
    private_class_method :to_settle

    # When a refund that failed can be marked as settled by hand; nil when it can be already. Airwallex may have made one it
    # never gave us, so nobody should pay the student another way before that. Nothing changes a failed refund before staff
    # do, so updated_at is when it failed.
    def self.settle_from(refund, now:)
      from = refund.updated_at + SHOWS_WITHIN if refund.airwallex_id.nil?
      from if from && from > now
    end

    def self.ask_once_more!(refund, now)
      if (from = settle_from(refund, now: now))
        raise Admin::Refused, "Airwallex may still have made this refund. It can be marked as settled from #{Copy.time(from)}: HiCoach asks Airwallex again then."
      end

      new(refund).look_for_it
      return if refund.failed?

      raise Admin::Refused, "Airwallex made this refund after all, so nothing was marked. The student gets it on their card: don't send it another way."
    rescue Unavailable
      raise Admin::Refused, "Airwallex couldn't be reached to check that this refund wasn't made after all. Nothing was marked: try again in a minute."
    end
    private_class_method :ask_once_more!

    def self.waiting(refund, by)
      raise Admin::Refused, "Only staff named to approve payouts can send money back." unless StaffMember.approves_payouts?(by)

      refund.with_lock do
        raise Admin::Refused, "That refund isn't waiting to be sent again." unless refund.failed? && !refund.settled_by_hand?

        yield
      end
    end
    private_class_method :waiting

    def initialize(refund)
      @refund = refund
    end

    # The CardRefund.
    def call
      found = Payments.gateway.refund(@refund.airwallex_id) if @refund.status == "sent"
      if found&.status == "failed" && @refund.card_payment then fail_with_disputes(found, @refund.card_payment)
      else move_on(found)
      end
      follow_up
      @refund
    end

    # Records the refund Airwallex has for a failed one, if it has one.
    def look_for_it
      @refund.with_lock do
        record(find) if @refund.failed? && !@refund.settled_by_hand?
        # No later run looks at one that is done.
        tell_sent if @refund.done?
      end
      follow_up
    end

    # What the student owes a disputed package follows whether the money for a decided lesson reached them, and what the
    # bank took of a payment whether HiCoach still has this money.
    def follow_up
      Chargeback.follow(@refund.card_payment, now: Time.current)
      ::Packages::PayBack.follow_up(@refund)
      ::Packages::Chargeback.follow([ @refund.package_purchase_id ], now: Time.current) if @refund.disagreement_id
    end

    private

    # found: Airwallex's answer about one it has.
    def move_on(found)
      @refund.with_lock do
        case @refund.status
        when "starting" then record(find || create)
        when "sent" then record(found) if found&.id == @refund.airwallex_id
        end
        # One that waits because money went back by hand: the student has money on their card already, so this would only
        # worry them. Staff look at it.
        tell_payer if @refund.failed? && !@refund.back_by_hand?
        tell_sent if @refund.done?
      end
    end

    # One Airwallex had is HiCoach's again, so the bank's money can cover less of another refund. Saved together with what
    # the bank's disputes come to then, or not at all: after a stop in between, the next run finds it as sent and does both.
    # Locked in the order Chargeback locks: the coach, the payment, the refund.
    def fail_with_disputes(found, payment)
      CoachLock.with(payment.occasion.coach_profile) do
        had = Chargeback.bank_has(payment.lock!)
        move_on(found)
        Chargeback.follow(payment, now: Time.current, had: had)
      end
    end

    # Who paid is told when the money doesn't go back, whatever it was for, and a lesson's coach too: once, also when staff send it again and that
    # fails too. A lesson's opens its disagreement, so without a decided one there is nothing to say. A removed coach's
    # package that their bank stops has its own notice (Packages::PayBack.follow_up).
    def tell_payer
      return if @refund.card_payment && (@refund.over_class_cost? || !about&.disagreement&.decided?)
      return if ::Packages::PayBack.says_why?(@refund) || told_it_waits?

      tell_once((about || @refund.paid).payer, "refund_failed")
      # The bank has that payment: the coach reads of the dispute, and HiCoach doesn't send this.
      return if @refund.failure_reason == DISPUTED

      coach = about&.coach_profile&.user
      tell_once(coach, "student_refund_failed", amount_cents: @refund.amount_cents) if coach && !Identity::Access.refused?(coach)
    end

    # The bank was asking already when staff decided, so the decision said that it waits (Disagreements::Page).
    def told_it_waits?
      decided = about&.disagreement&.decided_at
      decided.present? && @refund.waits_for_bank? && @refund.paid.card_disputes.any? { !_1.over? && _1.created_at <= decided }
    end

    # Who read that it couldn't be sent hears that it went back after all, once it can't fail any more ("done").
    def tell_sent
      payer = (about || @refund.paid).payer
      tell_once(payer, "refund_sent", amount_cents: @refund.amount_cents) if !@refund.class_month && told?(payer, "refund_failed")
    end

    def told?(user, kind) = Notification.where(user: user, kind: kind).exists?([ "data->>'refund_id' = ?", @refund.id ])

    def tell_once(user, kind, **data)
      return if told?(user, kind)

      data = { refund_id: @refund.id, **data }
      about ? Notify.about(about, user: user, kind: kind, data: data) : Notify.record(user: user, kind: kind, data: data)
    end

    # The lesson or the place in a class it is for, also when a package's credit had paid for the lesson (Disagreements::GiveBack).
    def about = @refund.disagreement&.subject || @refund.card_payment&.subject

    def intent_id = @refund.intent_id
    def find = Payments.gateway.find_refund(intent_id, @refund.request_id)

    # The Refund; nil once it has been recorded as refused.
    def create
      if Chargeback.why_no_refund(@refund)
        @refund.update!(status: "failed", failure_reason: DISPUTED)
        return
      end
      # Sums, not times: one made there while HiCoach was still saving this one counts too.
      if (by_hand = RefundedByHand.cents(@refund.paid) - @refund.by_hand_cents).positive?
        @refund.update!(status: "failed", failure_reason: "#{Copy.money(by_hand)} #{CardRefund::BACK_BY_HAND} and wasn't counted here, so this wasn't sent: " \
                                                          "the student could get it twice. Give back there what is still missing, then mark it settled by hand.")
        return
      end

      Payments.gateway.create_refund(intent_id, amount_cents: @refund.amount_cents, request_id: @refund.request_id)
    rescue RefundRefused => e
      # A refusal can also mean another try got there first.
      made = find
      return made if made

      Rails.logger.warn("Card refund #{@refund.id} refused: #{e.message}")
      @refund.update!(status: "failed", failure_reason: "#{CardRefund::REFUSED} (#{e.message})".first(250))
      nil
    rescue Unavailable => e
      # Since it was decided or last sent again: nothing else changes one that is starting.
      raise unless Payments.nothing_shown?(e, since: @refund.updated_at)

      @refund.update!(status: "failed", failure_reason: NOTHING_SHOWN)
      nil
    end

    def record(found)
      return unless found

      @refund.update!(status: found.status, airwallex_id: found.id, airwallex_status: found.state,
                      failure_reason: (found.failure_reason || "Airwallex gave no reason" if found.status == "failed"))
    end
  end
end
