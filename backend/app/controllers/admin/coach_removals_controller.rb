module Admin
  # Removing a coach from the coach's page, with students' unused package credit paid back
  # (Admin::CoachRemovals), and sending a pay-back that didn't go through again.
  class CoachRemovalsController < BaseController
    # POST /admin/coaches/:coach_id/removal {reason, cents}
    def create
      paid = CoachRemovals.remove(coach, reason: text_param(:reason), by: current_staff, now: Time.current, cents: params[:cents])
      students = paid.map(&:payer).uniq.size
      credit_left = CoachRemovals.plan(coach, now: Time.current).left_line
      late = paid.select(&:too_late?)
      back = if paid.any? then "#{Copy.money(paid.sum(&:cents))} is #{late == paid ? 'due' : 'going back'} to #{students == 1 ? '1 student' : "#{students} students"}."
      elsif credit_left then "No money goes back."
      else "No student had unused package credit to pay back."
      end
      waits = paid.select(&:waits).sum(&:cents)
      back += " #{Copy.money(waits)} of it isn't sent yet, because of a dispute with the bank: see below." if waits.positive?
      back += " #{CoachRemovals.too_late_line(late)}" if late.any?
      back = "#{back} #{credit_left} They are named below, under \"Credit that is not paid back\"." if credit_left
      left = SwitchedOff::Booked.new(coach.user, now: Time.current).left_line
      redirect_to page, **(left ? { alert: "#{name} is removed. #{back} #{AccountSwitchesController::LEFT}" } : { notice: "#{name} is removed. #{back}" })
    rescue Refused => e
      redirect_to page, **refusal(e)
    end

    # POST /admin/coaches/:coach_id/removal/refunds/:refund_id/again
    def refund_again
      refund = CardRefund.where(package_purchase_id: coach.package_purchases.select(:id)).find(params[:refund_id])
      Payments::SendRefund.again!(refund, by: current_staff)
      redirect_to page, notice: "#{Copy.money(refund.amount_cents)} is being sent back to the #{refund.package_purchase.paynow? ? 'bank account' : 'card'} again."
    rescue Refused => e
      redirect_to page, **refusal(e)
    end

    private

    def coach = @coach ||= CoachProfile.includes(:user).find(params[:coach_id])
    def name = coach.user.name
    def page = admin_coach_path(coach, anchor: "removal")
  end
end
