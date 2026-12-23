# Every 10 minutes while payments are on, and as soon as one is decided: money going back to a
# student's card (CardRefund) is sent to Airwallex, and one Airwallex has is asked after until the
# card's side accepts it or it fails. Staff see a failed one on the Disagreements page.
# One that fails for a reason nobody expected is reported, and the rest are still sent.
class CardRefundsJob < ApplicationJob
  include KeepsFailures

  queue_as :default

  def perform
    return unless Payments.on?

    CardRefund.under_way.find_each do |refund|
      take_up("CardRefund #{refund.id}")
      Payments::SendRefund.new(refund).call
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardRefundsJob: refund #{refund.id} left for the next run: #{e.message}")
      not_done("CardRefund #{refund.id}", e)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { refund_not_sent: "CardRefund #{refund.id}" })
    end
  end
end
