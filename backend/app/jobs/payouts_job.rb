# Every 5 minutes while payments are on (spec, "Payouts and earnings", 9 Dec 2026):
#
# - An approved payout that hasn't reached Airwallex yet is sent again (Payouts::Send looks for the
#   transfer first, so nothing is sent twice).
# - A payout with Airwallex is asked after, in case Airwallex's message about it never came; so is
#   one paid in the last few days, because a coach's bank can still turn a paid transfer away, and one that failed in
#   them with no transfer found, because it can have been made all the same.
# - One that fails for a reason nobody expected is reported, and the rest are still sent and asked after.
class PayoutsJob < ApplicationJob
  include KeepsFailures

  queue_as :default

  # A new payout is left to its own SendPayoutJob for this long.
  LEFT_TO_ITS_JOB = 2.minutes
  WATCHED_FOR = 3.days

  def perform
    return unless Payments.on?

    now = Time.current
    Payout.where(status: "starting").where(created_at: ..(now - LEFT_TO_ITS_JOB)).find_each do |payout|
      attempt(payout) { Payouts::Send.new(payout, now: now).call }
    end
    lately = now - WATCHED_FOR
    Payout.where(status: "sent").or(Payout.where(status: "paid", paid_at: lately..))
          .or(Payout.where(status: "failed", airwallex_id: nil, failed_at: lately..)).find_each do |payout|
      attempt(payout) { Payouts::Sync.new(payout, now: now).call }
    end
  end

  private

  def attempt(payout)
    take_up("Payout #{payout.id}")
    yield
  rescue Payments::Unavailable => e
    Rails.logger.warn("PayoutsJob: payout #{payout.id} left for the next run: #{e.message}")
    not_done("Payout #{payout.id}", e)
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { payout_not_brought_up_to_date: "Payout #{payout.id}" })
  end
end
