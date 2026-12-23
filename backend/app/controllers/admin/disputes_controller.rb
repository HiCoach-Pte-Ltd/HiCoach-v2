module Admin
  # Card charges students have disputed with their bank (spec, "Chargebacks in the app", 9 Dec
  # 2026): how HiCoach's staff are told, so they can answer in Airwallex with the lesson's evidence.
  # The Disputes link in the bar shows how many need an answer.
  class DisputesController < BaseController
    OVER_SHOWN = 50

    # GET /admin/disputes, and ?over=all for every one that is over
    def index
      disputes = CardDispute.includes(:coach_earnings, card_payment: [ :payer, :card_refunds, { lesson: [ :learner, { coach_profile: :user } ],
                                                          group_class_place: [ :learner, { group_class: { coach_profile: :user } } ] } ],
                                      package_purchase: [ :payer, :sport, :unpaid_charges, :card_refunds, { card_payment: :card_refunds }, { coach_profile: :user } ],
                                      class_month: [ :payer, :learner, :shares, :card_refunds, { group_class_series: { coach_profile: :user } } ])
      @open = disputes.where.not(status: CardDispute::OVER_STATUSES).order(Arel.sql("respond_by IS NULL, respond_by, opened_at"))
      @over_count = CardDispute.where(status: CardDispute::OVER_STATUSES).count
      @over = disputes.where(status: CardDispute::OVER_STATUSES).order(updated_at: :desc).limit(params[:over] == "all" ? nil : OVER_SHOWN)
    end

    # GET /admin/disputes/:id/evidence: a lesson's or class place's booking, answers, calendar events, chat and
    # reports in one page to print or save as a PDF, or a package's purchase, its credit, the lessons that
    # hold or used it and the chat. It shows the chat, so the opening is logged as for Chats. A month of a weekly class has none.
    def evidence
      dispute = CardDispute.includes(card_payment: [ { lesson: [ :learner, :payer, { coach_profile: :user } ] },
                                                     { group_class_place: [ :learner, :payer, { group_class: { coach_profile: :user } } ] } ],
                                     package_purchase: [ :payer, :sport, { coach_profile: :user } ])
                           .where(class_month_id: nil).find(params[:id])
      @evidence = DisputeEvidence.new(dispute, now: Time.current)
      ChatOpening.create!(staff: current_staff, conversation: @evidence.chat, opened_at: Time.current) if @evidence.chat
    end
  end
end
