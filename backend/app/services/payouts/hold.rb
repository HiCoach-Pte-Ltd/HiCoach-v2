module Payouts
  # Staff hold a coach's payout back from the list, with a reason, and release it later (decided
  # 9 Dec 2026). Only one that isn't with Airwallex can be held or released.
  class Hold
    def initialize(withdrawal, by:, now:)
      @withdrawal = withdrawal
      @by = by
      @now = now
    end

    def hold!(reason)
      reason = reason.to_s.squish
      raise Admin::Refused.new("Type why this payout is held back.", field: :reason) if reason.blank?
      raise Admin::Refused.new("Keep the reason to #{Withdrawal::HELD_REASON_MAX} characters.", field: :reason) if reason.length > Withdrawal::HELD_REASON_MAX

      change do
        # The first hold's name and reason stay.
        raise Admin::Refused, "That payout is held back already." if @withdrawal.held?

        @withdrawal.update!(held_at: @now, held_by: @by, held_reason: reason)
      end
    end

    # held_at: when the hold the page showed was made. One made since has another reason, which nobody read.
    def release!(held_at: nil)
      change do
        if held_at && @withdrawal.held? && @withdrawal.held_at.iso8601(6) != held_at
          raise Admin::Refused, "That payout was held back again while the page was open, so it stays held. Read why before you release it."
        end

        @withdrawal.update!(held_at: nil, held_by: nil, held_reason: nil)
      end
    end

    private

    def change
      CoachLock.with(@withdrawal.coach_profile) do
        @withdrawal.lock!
        raise Admin::Refused, "That payout is already with Airwallex, or paid." unless @withdrawal.to_send?

        yield
      end
      @withdrawal
    end
  end
end
