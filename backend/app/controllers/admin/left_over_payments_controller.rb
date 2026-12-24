module Admin
  # Money taken from a student's card that paid for nothing (LeftOverPayment): staff named to approve payouts say they
  # have settled it, on the Unpaid page, or send again what didn't go through to the card, on the Disagreements page.
  class LeftOverPaymentsController < BaseController
    # POST /left_over_payments/:id/settle. No money moves.
    def settle
      return redirect_to(admin_unpaid_lessons_path, alert: "Only staff named to approve payouts can mark this.") unless StaffMember.approves_payouts?(current_staff)

      left = LeftOverPayment.where(card_refund_id: nil).find(params[:id])
      money = "#{left.card_payment.payer.name}'s #{Copy.money(left.amount_cents)}"
      if !left.settled? && left.card_payment.card_disputes.still_open.any? { !_1.may_never_end? }
        return redirect_to(admin_unpaid_lessons_path, alert: "#{money} isn't marked as settled: the student's bank is still deciding about it. Wait until the dispute is over.")
      end

      if !left.settle(by: current_staff)
        redirect_to admin_unpaid_lessons_path, alert: "#{money} goes back to the card by itself, so there is nothing to settle."
      elsif left.saved_change_to_settled_at?
        redirect_to admin_unpaid_lessons_path, notice: "#{money} is marked as settled."
      else
        redirect_to admin_unpaid_lessons_path, notice: "#{money}: already settled by #{left.settled_by&.name || 'someone'} on #{sg_time(left.settled_at)}."
      end
    end

    # POST /left_over_payments/:id/refund_again: a refund that didn't go through.
    def refund_again
      left = LeftOverPayment.where.not(card_refund_id: nil).find(params[:id])
      Payments::SendRefund.again!(left.card_refund, by: current_staff)
      redirect_to admin_disagreements_path, notice: "#{Copy.money(left.amount_cents)} is being sent back to the card again."
    rescue Refused => e
      redirect_to admin_disagreements_path, alert: e.message
    end

    # POST /left_over_payments/:id/refund_again: a refund that didn't go through.
    def refund_again
      left = LeftOverPayment.where.not(card_refund_id: nil).find(params[:id])
      Payments::SendRefund.again!(left.card_refund, by: current_staff)
      redirect_to admin_disagreements_path, notice: "#{Copy.money(left.amount_cents)} is being sent back to the card again."
    rescue Refused => e
      redirect_to admin_disagreements_path, alert: e.message
    end
  end
end
