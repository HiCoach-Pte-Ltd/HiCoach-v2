module Admin
  # Money taken from a student's card that paid for nothing (LeftOverPayment): staff named to approve payouts say they
  # have settled it. It is listed on the Unpaid page.
  class LeftOverPaymentsController < BaseController
    # POST /left_over_payments/:id/settle. No money moves.
    def settle
      return redirect_to(admin_unpaid_lessons_path, alert: "Only staff named to approve payouts can mark this.") unless StaffMember.approves_payouts?(current_staff)

      left = LeftOverPayment.find(params[:id])
      money = "#{left.card_payment.payer.name}'s #{Copy.money(left.amount_cents)}"
      if !left.settled? && left.card_payment.card_disputes.still_open.any? { !_1.may_never_end? }
        return redirect_to(admin_unpaid_lessons_path, alert: "#{money} isn't marked as settled: the student's bank is still deciding about it. Wait until the dispute is over.")
      end

      settled = left.with_lock { left.update!(settled_at: Time.current, settled_by: current_staff) unless left.settled? }
      return redirect_to(admin_unpaid_lessons_path, notice: "#{money} is marked as settled.") if settled

      redirect_to admin_unpaid_lessons_path, notice: "#{money}: already settled by #{left.settled_by&.name || 'someone'} on #{sg_time(left.settled_at)}."
    end
  end
end
