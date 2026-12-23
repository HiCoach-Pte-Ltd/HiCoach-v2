module Admin
  # Removing a coach from the coach's page, with students' unused package credit paid back
  # (Admin::CoachRemovals), and sending a pay-back that didn't go through again.
  class CoachRemovalsController < BaseController
    # POST /admin/coaches/:coach_id/removal {reason}
    def create
      paid = CoachRemovals.remove(coach, reason: text_param(:reason), by: current_staff, now: Time.current)
      students = paid.map(&:payer).uniq.size
      back = if paid.empty? then "No student had unused package credit to pay back."
      else "#{Copy.money(paid.sum(&:cents))} is going back to #{students == 1 ? '1 student' : "#{students} students"}."
      end
      waits = paid.select(&:waits).sum(&:cents)
      back += " #{Copy.money(waits)} of it isn't sent yet, because of a dispute with the bank: see below." if waits.positive?
      left = SwitchedOff::Booked.new(coach.user, now: Time.current).left_line
      redirect_to page, **(left ? { alert: "#{name} is removed. #{back} #{AccountSwitchesController::LEFT}" } : { notice: "#{name} is removed. #{back}" })
    rescue Refused => e
      redirect_to page, alert: e.message
    end

    # POST /admin/coaches/:coach_id/removal/refunds/:refund_id/again
    def refund_again
      refund = CardRefund.failed.where(package_purchase_id: coach.package_purchases.select(:id)).find(params[:refund_id])
      Payments::SendRefund.again!(refund, by: current_staff)
      redirect_to page, notice: "#{Copy.money(refund.amount_cents)} is being sent back to the card again."
    rescue Refused => e
      redirect_to page, alert: e.message
    end

    private

    def coach = @coach ||= CoachProfile.includes(:user).find(params[:coach_id])
    def name = coach.user.name
    def page = admin_coach_path(coach, anchor: "removal")
  end
end
