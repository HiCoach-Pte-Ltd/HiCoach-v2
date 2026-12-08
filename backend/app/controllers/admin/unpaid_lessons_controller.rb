module Admin
  # Lessons that went ahead and aren't paid for (spec, "A lesson that is still unpaid", decided
  # 9 Dec 2026): how HiCoach's staff are told. The Unpaid link in the bar shows how many are owed.
  class UnpaidLessonsController < BaseController
    PAID_SHOWN = 50

    # GET /admin/unpaid_lessons
    def index
      charges = UnpaidCharge.includes(:payer, lesson: [ :learner, { coach_profile: :user } ])
      @owing = charges.owing.order(:created_at)
      @paid = charges.where.not(paid_at: nil).order(paid_at: :desc).limit(PAID_SHOWN)
    end
  end
end
