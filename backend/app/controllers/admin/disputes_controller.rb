module Admin
  # Card charges students have disputed with their bank (spec, "Chargebacks in the app", 9 Dec
  # 2026): how HiCoach's staff are told, so they can answer in Airwallex with the lesson's evidence.
  # The Disputes link in the bar shows how many wait for staff (StaffWork.disputes_count).
  class DisputesController < BaseController
    OVER_SHOWN = 50
    NOT_REACHED = "Airwallex can't be reached just now, so nothing is recorded. Try again in a few minutes.".freeze

    # GET /admin/disputes, and ?over=all&page=2 for every one that is over, a page at a time
    def index
      disputes = CardDispute.includes(:coach_earnings, :refund_recorded_by, :no_refund_by, :ended_by, card_payment: [ :payer, :card_refunds, :card_disputes, :left_over_payment, { lesson: [ :learner, { coach_profile: :user } ],
                                                          group_class_place: [ :learner, { group_class: { coach_profile: :user } } ] } ],
                                      package_purchase: [ :payer, :sport, :unpaid_charges, :card_refunds, { card_payment: :card_refunds }, { coach_profile: :user } ],
                                      class_month: [ :payer, :learner, :shares, :card_refunds, { group_class_series: { coach_profile: :user } } ])
      # An enquiry HiCoach accepted isn't done with until its refund is recorded, so it stands with the open ones.
      waiting = CardDispute.refund_waiting.map(&:id)
      # One whose day is over stands under those that can still be answered.
      @open = disputes.still_open.or(disputes.where(id: waiting)).order(Arel.sql("card_disputes.status <> 'REQUIRES_RESPONSE', respond_by IS NULL, respond_by, opened_at"))
                      .sort_by.with_index { |dispute, place| [ dispute.answer_missed? ? 1 : (dispute.needs_answer? ? 0 : (waiting.include?(dispute.id) ? 1 : 2)), place ] }
      over = disputes.over.where.not(id: waiting).order(updated_at: :desc, id: :desc)
      @over_count = over.count(:all)
      @over = params[:over] == "all" ? in_pages(over) : over.limit(OVER_SHOWN)
      @approver = StaffMember.approves_payouts?(current_staff)
    end

    # GET /admin/disputes/:id/refunds: HiCoach accepted the bank's enquiry; which refund at Airwallex was for it.
    def refunds
      @dispute = CardDispute.find(params[:id])
      @refunds = chargeback(@dispute).refunds_to_record(by: current_staff)
    rescue Refused => e
      redirect_to admin_disputes_path, alert: e.message
    rescue Payments::Unavailable
      redirect_to admin_disputes_path, alert: NOT_REACHED
    end

    # POST /admin/disputes/:id/record_refund {refund_ids}
    def record_refund
      dispute = CardDispute.find(params[:id])
      recorded = chargeback(dispute).record_refund(Array.wrap(params[:refund_ids]).grep(String), by: current_staff)
      redirect_to admin_disputes_path, notice: "#{Copy.money(recorded.refunded_cents)} is recorded as refunded for the bank's enquiry."
    rescue Refused => e
      redirect_to refunds_admin_dispute_path(dispute), alert: e.message
    rescue Payments::Unavailable
      redirect_to admin_disputes_path, alert: NOT_REACHED
    end

    # POST /admin/disputes/:id/no_refund: nothing was refunded for the enquiry, so it doesn't wait for staff any more, and a
    # removed coach is paid what is left.
    def no_refund
      dispute = CardDispute.find(params[:id])
      chargeback(dispute).no_refund(by: current_staff)
      said = dispute.coach_profile.removed_at ? "Noted. The coach's last payout doesn't wait for this any more." : "Noted. This doesn't count as waiting any more."
      redirect_to admin_disputes_path(anchor: "over"), notice: said
    rescue Refused => e
      redirect_to admin_disputes_path, alert: e.message
    end

    # POST /admin/disputes/:id/end_enquiry {note}: Airwallex never says how it ends (Payments::Chargeback.end_enquiry!).
    def end_enquiry
      Payments::Chargeback.end_enquiry!(CardDispute.find(params[:id]), note: text_param(:note), by: current_staff, now: Time.current)
      redirect_to admin_disputes_path, notice: "The enquiry is ended. A refund that waited for it can be sent from Disagreements."
    rescue Refused => e
      redirect_to admin_disputes_path, alert: e.message
    rescue Payments::Unavailable
      redirect_to admin_disputes_path, alert: NOT_REACHED.sub("recorded", "changed")
    end

    # GET /admin/disputes/:id/evidence: a lesson's or class place's booking, answers, calendar events, chat and
    # reports in one page to print or save as a PDF, or a package's purchase, its credit, the lessons that
    # hold or used it and the chat. It shows the chat, so the opening is logged as for Chats. A month of a weekly class has none, nor a payment that bought nothing.
    def evidence
      dispute = CardDispute.includes(card_payment: [ { lesson: [ :learner, :payer, { coach_profile: :user } ] },
                                                     { group_class_place: [ :learner, :payer, { group_class: { coach_profile: :user } } ] } ],
                                     package_purchase: [ :payer, :sport, { coach_profile: :user } ])
                           .find(params[:id])
      raise ActiveRecord::RecordNotFound unless dispute.evidence?

      @evidence = DisputeEvidence.new(dispute, now: Time.current)
      ChatOpening.create!(staff: current_staff, conversation: @evidence.chat, opened_at: Time.current) if @evidence.chat
    end

    private

    def chargeback(dispute) = Payments::Chargeback.new(dispute.airwallex_id, now: Time.current)
  end
end
