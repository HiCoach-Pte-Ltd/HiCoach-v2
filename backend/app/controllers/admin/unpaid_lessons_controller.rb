module Admin
  # Lessons that went ahead and aren't paid for (spec, "A lesson that is still unpaid", decided
  # 9 Dec 2026): how HiCoach's staff are told. The Unpaid link in the bar shows how many are owed.
  # Staff named to approve payouts can have HiCoach cover the coach, or mark a lesson paid outside
  # the app (decided 9 Dec 2026); everyone else sees the page. Money taken from a card that paid for
  # nothing is listed here too (LeftOverPayment, LeftOverPaymentsController), and money the old app took
  # for a lesson that was then cancelled free, for staff to give back in Stripe (OldAppRefundsController). So are classes to
  # ask the coach about (GroupClasses::WasHeld).
  class UnpaidLessonsController < BaseController
    PAID_SHOWN = 50

    # GET /unpaid_lessons, and ?paid=all&page=2 for every one paid since, a page at a time
    def index
      charges = UnpaidCharge.includes(:payer, :covered_by, :marked_paid_by, lesson: [ :learner, { coach_profile: :user } ],
                                                                                        group_class_place: [ :learner, { group_class: { coach_profile: :user } } ],
                                                                                        package_purchase: [ :sport, { coach_profile: :user } ])
      @owing = charges.owing.order(:created_at)
      @paid_count = UnpaidCharge.where.not(paid_at: nil).count
      paid = charges.where.not(paid_at: nil).order(paid_at: :desc, id: :desc)
      @paid = params[:paid] == "all" ? in_pages(paid) : paid.limit(PAID_SHOWN)
      @left_over = LeftOverPayment.open.order(:created_at)
                                  .includes(card_payment: [ :payer, :left_over_payment, { card_disputes: :coach_earnings,
                                                                      lesson: [ :learner, :unpaid_charge, { coach_profile: :user } ],
                                                                      group_class_place: [ :learner, :unpaid_charge, { group_class: { coach_profile: :user } } ] } ])
      @settled = LeftOverPayment.where.not(settled_at: nil).order(settled_at: :desc).limit(PAID_SHOWN)
                                .includes(:settled_by, card_payment: [ :payer, :card_disputes, { lesson: [ :unpaid_charge, { coach_profile: :user } ],
                                                                       group_class_place: [ :unpaid_charge, { group_class: { coach_profile: :user } } ] } ])
      @to_give_back = Lesson.old_app_to_give_back.includes(:payer, :cancellation, coach_profile: :user).order(:starts_at)
      # shortcut: every one is listed, a page at a time if there are ever more than a few (Lesson.old_app_to_give_back).
      @given_back = OldAppRefund.includes(:given_back_by, :undone_by, lesson: [ :payer, { coach_profile: :user } ]).order(given_back_at: :desc)
      @to_ask = GroupClasses::WasHeld.to_ask(Time.current)
      @approver = StaffMember.approves_payouts?(current_staff)
    end

    # POST /unpaid_lessons/:id/cover
    def cover
      act do
        Payments::Unpaid.cover(charge, by: current_staff, now: Time.current)
        "HiCoach has paid #{coach_name} #{Copy.money(charge.fee.coach_receives_cents(charge.amount_cents))} for the #{charge.noun}. "           "#{charge.payer.name} still owes #{Copy.money(charge.amount_cents)}."
      end
    end

    # POST /unpaid_lessons/:id/paid {to: hicoach | coach}
    def paid
      to = params[:to].to_s
      raise ActionController::BadRequest, "paid to #{to}" unless UnpaidCharge::PAID_TO.include?(to)

      act do
        Payments::Unpaid.mark_paid(charge, to: to, by: current_staff, now: Time.current)
        "#{charge.payer.name}'s #{Copy.money(charge.amount_cents)} is marked as paid #{to == 'coach' ? "to #{coach_name}" : 'to HiCoach'}."
      end
    end

    private

    def charge = @charge ||= UnpaidCharge.includes(:payer, lesson: { coach_profile: :user }).find(params[:id])
    def coach_name = charge.coach_profile.user.name

    def act
      redirect_to admin_unpaid_lessons_path, notice: yield
    rescue Refused => e
      redirect_to admin_unpaid_lessons_path, **refusal(e)
    rescue Payments::Unavailable
      redirect_to admin_unpaid_lessons_path, alert: "Airwallex can't be reached just now, so it isn't marked yet. Try again in a few minutes."
    end
  end
end
