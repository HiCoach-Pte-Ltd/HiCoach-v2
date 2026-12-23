module Payments
  # Asks Airwallex to send a CardRefund back to the card, and later what came of it. Airwallex is
  # first asked whether it already has one for this request_id (an earlier try whose answer was
  # lost), so money never goes back twice. Raises Unavailable when Airwallex can't be reached: the
  # refund stays as it is and CardRefundsJob tries again. One whose payment the student's bank has isn't sent
  # (Chargeback.why_no_refund): it fails, so that staff see it.
  class SendRefund
    DISPUTED = "The payment was disputed with the bank before the refund was sent".freeze
    NOTE_LENGTH = 500

    # Sends a refund that failed once more. Raises Admin::Refused. One Airwallex never gave us keeps its request_id: it can
    # have been made and its answer lost, and Airwallex refuses the same number twice, so it can't be paid a second time.
    def self.again!(refund, by:)
      waiting(refund, by) do
        if (why = Chargeback.why_no_refund(refund)) then raise Admin::Refused, why end

        refund.update!(status: "starting", request_id: refund.airwallex_id ? SecureRandom.uuid : refund.request_id, airwallex_id: nil, airwallex_status: nil, failure_reason: nil)
      end
      CardRefundsJob.perform_later
      refund
    end

    # Staff settled a refund that failed another way: it is never sent from here again, and leaves the count. It moves no
    # money. note: what they checked at Airwallex. Raises Admin::Refused.
    def self.by_hand!(refund, note:, by:, now:)
      raise Admin::Refused, "Write what you checked at Airwallex and how it was settled." if note.blank?
      raise Admin::Refused, "Keep it to #{NOTE_LENGTH} characters." if note.length > NOTE_LENGTH

      waiting(refund, by) do
        raise Admin::Refused, Chargeback.why_no_refund(refund) unless Chargeback.can_settle?(refund)

        refund.update!(settled_by: by, settled_at: now, settled_note: note)
      end
      refund
    end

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
      @refund.with_lock do
        case @refund.status
        when "starting" then record(find || create)
        when "sent" then record(Payments.gateway.refund(@refund.airwallex_id))
        end
        tell_payer if @refund.failed?
      end
      @refund
    end

    private

    # Who paid was told that the money goes back when HiCoach decided (lesson_disagreement_decided), so they are told
    # when it doesn't: once, also when staff send it again and that fails too.
    def tell_payer
      about = disagreement&.subject or return
      payer = (@refund.class_month || about).payer
      return if Notification.where(user: payer, kind: "refund_failed").exists?([ "data->>'refund_id' = ?", @refund.id ])

      Notify.about(about, user: payer, kind: "refund_failed", data: { refund_id: @refund.id })
    end

    # The decided disagreement it is for; nil for a refund that isn't one's. A month's is the latest decided before it
    # about a class that parent's months cover (Disagreement#failed_refund has the same limit).
    def disagreement
      return @refund.card_payment.subject.disagreement if @refund.card_payment

      month = @refund.class_month or return
      Disagreement.where(outcome: "refunded", decided_at: ..@refund.created_at).joins(group_class_place: :group_class)
                  .where(group_class_places: { learner_id: month.learner_id, monthly: true }, group_classes: { group_class_series_id: month.group_class_series_id })
                  .order(decided_at: :desc).find { _1.group_class_place.month_payer == month.payer }
    end

    def intent_id = @refund.intent_id
    def find = Payments.gateway.find_refund(intent_id, @refund.request_id)

    # The Refund; nil once it has been recorded as refused.
    def create
      if Chargeback.why_no_refund(@refund)
        @refund.update!(status: "failed", failure_reason: DISPUTED)
        return
      end

      Payments.gateway.create_refund(intent_id, amount_cents: @refund.amount_cents, request_id: @refund.request_id)
    rescue RefundRefused => e
      # A refusal can also mean another try got there first.
      made = find
      return made if made

      Rails.logger.warn("Card refund #{@refund.id} refused: #{e.message}")
      @refund.update!(status: "failed", failure_reason: "Airwallex wouldn't make the refund (#{e.message})".first(250))
      nil
    end

    def record(found)
      return unless found

      @refund.update!(status: found.status, airwallex_id: found.id, airwallex_status: found.state,
                      failure_reason: (found.failure_reason || "Airwallex gave no reason" if found.status == "failed"))
    end
  end
end
