# The Sunday payouts (spec, "Payouts and earnings", 9 Dec 2026): coaches withdraw from their wallet
# by Saturday 11:59 pm, and on Sunday staff approve the list in the admin panel, which tells
# Airwallex to send each one from HiCoach's balance to the coach's bank account.
#
# - Payouts::List: what the admin page shows.
# - Payouts::Hold: staff hold one back, with a reason, and release it.
# - Payouts::Approve: approving the list (or sending one again) starts a Payout for each withdrawal.
# - Payouts::Send: asks Airwallex for the transfer. Payouts::Sync: asks Airwallex what came of it.
# - Payouts::Outcome: records the answer on the payout and its withdrawal, and tells the coach.
module Payouts
  # Staff are warned when paying the list would leave less than this in the Airwallex account, for
  # refunds and chargebacks (decided 9 Dec 2026: S$500, to be changed later if need be).
  BUFFER_CENTS = 50_000
  # What the coach sees beside the money on their bank statement.
  REFERENCE = "HiCoach payout".freeze
end
