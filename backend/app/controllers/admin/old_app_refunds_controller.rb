module Admin
  # "Given back" beside a lesson the old app was paid for (OldAppRefund), on the Unpaid page: staff named to approve payouts
  # say what they refunded in Stripe, or that it wasn't after all. No money moves.
  class OldAppRefundsController < BaseController
    # POST /old_app_refunds {lesson_id, amount: "80.00"}
    def create
      approver!
      cents = self.cents(text_param(:amount))
      lesson = Lesson.find(params[:lesson_id])
      # The coach's lock, so two presses make one mark, and staff don't decide in the same moment that it went ahead.
      made = CoachLock.with(lesson.coach_profile) do
        lesson.old_app_refunds.create!(amount_cents: cents, given_back_at: Time.current, given_back_by: current_staff) if Lesson.old_app_to_give_back.exists?(lesson.id)
      end
      return back(notice: "#{Copy.money(cents)} is marked as given back to #{lesson.payer.name}.") if made

      first = lesson.old_app_refunds.standing.first
      # On again since they opened the page: staff decided that it went ahead after all (Disagreements::ChargeAfterAll).
      if first.nil? && lesson.paid_in_old_app && %w[confirmed completed].include?(lesson.reload.status)
        raise Refused, "This lesson is on, so it isn't marked. If its money went back already, tell Joshua: nobody pays for the lesson now."
      end
      raise Refused, "This lesson has nothing to give back." unless first

      back(notice: "Already marked: #{Copy.money(first.amount_cents)}, by #{first.given_back_by.name} on #{sg_time(first.given_back_at)}.")
    rescue Refused => e
      back(**refusal(e))
    end

    # DELETE /old_app_refunds/:id: marked by mistake. The lesson is back on the list, and the mark is kept as undone.
    def destroy
      approver!
      refund = OldAppRefund.find(params[:id])
      refund.with_lock { refund.update!(undone_at: Time.current, undone_by: current_staff) unless refund.undone? }
      money = "#{refund.lesson.payer.name}'s #{Copy.money(refund.amount_cents)}"
      # On again: decided that it went ahead after all (Disagreements::ChargeAfterAll).
      return back(notice: "#{money} isn't marked as given back any more. The lesson stays on, as paid for in the old app.") unless Lesson.old_app_to_give_back.exists?(refund.lesson_id)

      back(notice: "#{money} is to give back again. The lesson isn't put on again.")
    rescue Refused => e
      back(**refusal(e))
    end

    private

    def back(**said) = redirect_to(admin_unpaid_lessons_path, **said)

    def approver!
      raise Refused, "Only staff named to approve payouts can mark this." unless StaffMember.approves_payouts?(current_staff)
    end

    # "80" -> 8000, "80.50" -> 8050.
    def cents(typed)
      match = /\A(\d{1,4})(?:\.(\d{2}))?\z/.match(typed.to_s.strip)
      cents = match && match[1].to_i * 100 + match[2].to_i
      return cents if cents&.positive?

      raise Refused, "Type what you gave back in dollars, like 80 or 80.50."
    end
  end
end
