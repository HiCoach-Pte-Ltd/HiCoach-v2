module Admin
  # Card charges students have disputed with their bank (spec, "Chargebacks in the app", 9 Dec
  # 2026): how HiCoach's staff are told, so they can answer in Airwallex with the lesson's evidence.
  # The Disputes link in the bar shows how many need an answer.
  class DisputesController < BaseController
    OVER_SHOWN = 50

    # GET /admin/disputes
    def index
      disputes = CardDispute.includes(card_payment: [ :payer, { lesson: [ :learner, { coach_profile: :user } ],
                                                          group_class_place: [ :learner, { group_class: { coach_profile: :user } } ] } ])
      @open = disputes.where.not(status: CardDispute::OVER_STATUSES).order(Arel.sql("respond_by IS NULL, respond_by, opened_at"))
      @over = disputes.where(status: CardDispute::OVER_STATUSES).order(updated_at: :desc).limit(OVER_SHOWN)
    end
  end
end
