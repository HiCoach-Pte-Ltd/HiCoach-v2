module Admin
  # Card charges students have disputed with their bank (spec, "Chargebacks in the app", 9 Dec
  # 2026): how HiCoach's staff are told, so they can answer in Airwallex with the lesson's evidence.
  # The Disputes link in the bar shows how many need an answer.
  class DisputesController < BaseController
    OVER_SHOWN = 50

    # GET /admin/disputes
    def index
      disputes = CardDispute.includes(card_payment: [ :payer, { lesson: [ :learner, { coach_profile: :user } ],
                                                          group_class_place: [ :learner, { group_class: { coach_profile: :user } } ] } ],
                                      package_purchase: [ :payer, :sport, :unpaid_charges, :card_refunds, { coach_profile: :user } ])
      @open = disputes.where.not(status: CardDispute::OVER_STATUSES).order(Arel.sql("respond_by IS NULL, respond_by, opened_at"))
      @over = disputes.where(status: CardDispute::OVER_STATUSES).order(updated_at: :desc).limit(OVER_SHOWN)
    end

    # GET /admin/disputes/:id/evidence: a lesson's or class place's booking, answers, calendar events, chat and
    # reports in one page to print or save as a PDF. It shows the chat, so the opening is logged as for Chats.
    # shortcut: a disputed package has no evidence page (not found); build one from its purchase, the lessons
    # its credit paid for and the chat when a package dispute is first fought.
    def evidence
      dispute = CardDispute.where.not(card_payment_id: nil)
                           .includes(card_payment: [ { lesson: [ :learner, :payer, { coach_profile: :user } ] },
                                                     { group_class_place: [ :learner, :payer, { group_class: { coach_profile: :user } } ] } ])
                           .find(params[:id])
      @evidence = DisputeEvidence.new(dispute)
      ChatOpening.create!(staff: current_staff, conversation: @evidence.chat, opened_at: Time.current) if @evidence.chat
    end
  end
end
