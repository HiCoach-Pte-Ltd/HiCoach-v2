module Admin
  # Card charges students have disputed with their bank (spec, "Chargebacks in the app", 9 Dec
  # 2026): how HiCoach's staff are told, so they can answer in Airwallex with the lesson's evidence.
  # The Disputes link in the bar shows how many need an answer.
  class DisputesController < BaseController
    OVER_SHOWN = 50

    # GET /admin/disputes, and ?over=all for every one that is over
    def index
      disputes = CardDispute.includes(:coach_earnings, :refund_recorded_by, card_payment: [ :payer, :card_refunds, { lesson: [ :learner, { coach_profile: :user } ],
                                                          group_class_place: [ :learner, { group_class: { coach_profile: :user } } ] } ],
                                      package_purchase: [ :payer, :sport, :unpaid_charges, :card_refunds, { coach_profile: :user } ],
                                      class_month: [ :payer, :learner, :shares, :card_refunds, { group_class_series: { coach_profile: :user } } ])
      @open = disputes.still_open.order(Arel.sql("status <> 'REQUIRES_RESPONSE', respond_by IS NULL, respond_by, opened_at"))
      @over_count = CardDispute.over.count
      @over = disputes.over.order(updated_at: :desc).limit(params[:over] == "all" ? nil : OVER_SHOWN)
      @approver = StaffMember.approves_payouts?(current_staff)
    end

    # POST /admin/disputes/:id/record_refund: HiCoach accepted the bank's enquiry and refunded it at Airwallex.
    def record_refund
      dispute = Payments::Chargeback.new(CardDispute.find(params[:id]).airwallex_id, now: Time.current).record_refund(by: current_staff)
      redirect_to admin_disputes_path, notice: "#{Copy.money(dispute.refunded_cents)} is recorded as refunded at Airwallex."
    rescue Refused => e
      redirect_to admin_disputes_path, alert: e.message
    rescue Payments::Unavailable
      redirect_to admin_disputes_path, alert: "Airwallex can't be reached just now, so nothing is recorded. Try again in a few minutes."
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
  end
end
