module Admin
  # Money taken from a student's card that paid for nothing (LeftOverPayment): staff named to approve payouts say they
  # have settled it. It is listed on the Unpaid page.
  class LeftOverPaymentsController < BaseController
    # POST /left_over_payments/:id/settle. No money moves.
    def settle
      return redirect_to(admin_unpaid_lessons_path, alert: "Only staff named to approve payouts can mark this.") unless StaffMember.approves_payouts?(current_staff)

      left = LeftOverPayment.find(params[:id])
      left.with_lock { left.update!(settled_at: Time.current, settled_by: current_staff) unless left.settled? }
      redirect_to admin_unpaid_lessons_path, notice: "#{left.card_payment.payer.name}'s #{Copy.money(left.amount_cents)} is marked as settled."
    end
  end
end
