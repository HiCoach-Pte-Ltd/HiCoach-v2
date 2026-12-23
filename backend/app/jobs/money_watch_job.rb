# Every hour: asks Airwallex something small. Every job that needs it waits and tries again, so with Airwallex down, or
# its key refused, nobody at HiCoach would hear that no card is charged and no payout sent. Two tries ten minutes apart,
# then an "Error report:" line, which emails staff (docs/deploy/live.md, "Watching it").
class MoneyWatchJob < ApplicationJob
  queue_as :default

  retry_on Payments::Unavailable, wait: 10.minutes, attempts: 2 do |_job, error|
    Rails.error.report(error, handled: true, context: { what_it_means: "Airwallex can't be reached: holds, charges and payouts wait until it answers" })
  end

  def perform
    Payments.gateway.balance_cents if Payments.on?
  end
end
