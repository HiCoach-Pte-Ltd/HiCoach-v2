module Payouts
  # A coach's first payout waits until staff have checked their ID (Admin::Verification; D132, Joshua, 26 Dec 2026). The
  # mark a coach had in the old app is no check of an ID. Once one payout has arrived this is over for good, also if the
  # badge is taken away later: staff can hold a payout back.
  #
  # Where no payout can be sent (no Airwallex keys) nobody waits.
  module IdFirst
    WAITS = "Waits: ID not checked yet".freeze

    # The coaches whose first payout waits. A payout that failed, or that Airwallex is still sending, hasn't arrived.
    def self.coaches
      return CoachProfile.none unless Payments.on?

      paid = Withdrawal.where(id: Payout.where(status: "paid").select(:withdrawal_id)).select(:coach_profile_id)
      CoachProfile.where(id_checked_at: nil).where.not(id: paid)
    end

    def self.waits?(coach) = coaches.exists?(coach.id)
  end
end
