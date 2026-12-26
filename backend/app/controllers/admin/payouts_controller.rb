module Admin
  # The Sunday payouts (spec, "Payouts and earnings", 9 Dec 2026): the withdrawals to pay, holding
  # one back, and approving the list, which tells Airwallex to send each one. Any staff member sees
  # the page and can hold a payout back; only those named to approve payouts on the staff list can
  # approve or send again. The Payouts link in the bar shows how many are waiting to be sent.
  class PayoutsController < BaseController
    # GET /payouts
    def index
      @list = Payouts::List.new(now: Time.current)
      # Coaches, students and parents who closed their account and left something only staff can settle.
      @closed = Coach::CloseAccount.for_staff(now: Time.current)
      @closed[:unpaid] += Coach::RemovedPayout.for_staff(now: Time.current)
      @closed_students = Student::CloseAccount.for_staff(now: Time.current)
      @ids = Coach::IdPictures.waiting
      @approver = StaffMember.approves_payouts?(current_staff)
    end

    # POST /payouts/approve {count, total_cents, listed}: what the page showed, so a list that has changed
    # since isn't sent unseen.
    def approve
      act do
        sent = Payouts::Approve.new(staff: current_staff, now: Time.current).call(count: params[:count], total_cents: params[:total_cents],
                                                                                             listed: text_param(:listed))
        left = params[:count].to_i - sent.size
        [ "Approved. #{sent.size} #{sent.size == 1 ? 'payout is' : 'payouts are'} being sent: " \
          "#{Copy.money(sent.sum(&:amount_cents))} in all. This page shows what Airwallex says came of each.",
          ("#{left} of the #{params[:count].to_i} on your list changed meanwhile, or someone else approved them, so you didn't send them." if left.positive?) ].compact.join(" ")
      end
    end

    # POST /payouts/:id/send_again {total_cents, bank_account_id}: one failed payout, sent again now, if the amount and
    # the account are still the ones the page asked about.
    def send_again
      act do
        Payouts::Approve.new(staff: current_staff, now: Time.current, only: withdrawal)
                       .call(count: 1, total_cents: params[:total_cents], bank_account_id: params[:bank_account_id].to_s)
        "#{coach_name}'s #{Copy.money(withdrawal.amount_cents)} is being sent again."
      end
    end

    # POST /payouts/:id/hold {reason}
    def hold
      act do
        Payouts::Hold.new(withdrawal, by: current_staff, now: Time.current).hold!(text_param(:reason))
        "#{coach_name}'s #{Copy.money(withdrawal.amount_cents)} is held back."
      end
    end

    # DELETE /payouts/:id/hold {held_at}
    def release
      act do
        Payouts::Hold.new(withdrawal, by: current_staff, now: Time.current).release!(held_at: text_param(:held_at).presence)
        "#{coach_name}'s #{Copy.money(withdrawal.amount_cents)} is back on the list."
      end
    end

    # POST /payouts/:id/dealt_with: one that arrived twice.
    def dealt_with
      act do
        Payouts::List.deal_with_twice(withdrawal, by: current_staff, now: Time.current)
        "#{coach_name}'s withdrawal that was sent twice is dealt with."
      end
    end

    # POST /payouts/check: asks Airwallex now where each payout it has stands.
    def check
      act do
        raise Refused, "Payouts can't be checked here: this site has no Airwallex keys." unless Payments.on?

        airwallex_answers!
        unless PayoutsJob.new.perform
          raise Refused, "HiCoach couldn't check every payout with Airwallex. It asks again by itself every 5 minutes."
        end

        "Checked with Airwallex."
      end
    end

    private

    # PayoutsJob leaves what it can't ask for its next run without saying so, so Airwallex is asked something first.
    def airwallex_answers!
      Payments.gateway.balance_cents
    rescue Payments::Unavailable
      raise Refused, "Airwallex couldn't be reached, so nothing was checked. HiCoach asks again by itself every 5 minutes."
    end

    def withdrawal = @withdrawal ||= Withdrawal.includes(coach_profile: :user).find(params[:id])
    def coach_name = withdrawal.coach_profile.user.name

    def act
      redirect_to admin_payouts_path, notice: yield
    rescue Refused => e
      redirect_to admin_payouts_path, **refusal(e)
    end
  end
end
