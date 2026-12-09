# Sends one approved payout to Airwallex (Payouts::Approve queues one for each). When Airwallex
# can't be reached the payout is left as it is, and PayoutsJob tries again.
class SendPayoutJob < ApplicationJob
  queue_as :default

  def perform(payout_id)
    payout = Payout.find_by(id: payout_id)
    Payouts::Send.new(payout, now: Time.current).call if payout
  rescue Payments::Unavailable => e
    Rails.logger.warn("SendPayoutJob: payout #{payout_id} not sent yet: #{e.message}")
  end
end
