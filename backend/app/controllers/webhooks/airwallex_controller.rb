module Webhooks
  # Where Airwallex tells HiCoach that something changed on its side (a webhook: a signed message
  # Airwallex sends to this address). Nothing in a message is believed as it stands: the signature
  # is checked, and then HiCoach asks Airwallex itself what is true (Payments::Webhook).
  #
  # The address isn't there until the message secret is stored (AIRWALLEX_WEBHOOK_SECRET) and
  # payments are on. Airwallex sends a message again, for about three days, until it is answered
  # with 200: so a message HiCoach couldn't act on yet is answered 503.
  #
  # When one was last taken in, and last refused, is kept for MoneyWatchJob, which tells staff.
  class AirwallexController < ActionController::API
    # POST /webhooks/airwallex
    def create
      return head :not_found unless Payments.on? && Payments::Webhook.secret

      Payments::Webhook.new(body: request.raw_post, timestamp: request.headers["x-timestamp"],
                            signature: request.headers["x-signature"], now: Time.current).call
      JobRun.finished!(MoneyWatchJob::HEARD, at: Time.current)
      head :ok
    rescue Payments::Webhook::Rejected => e
      Rails.logger.warn("Airwallex message refused: #{e.message}")
      JobRun.finished!(MoneyWatchJob::REFUSED, at: Time.current)
      head :bad_request
    rescue Payments::Unavailable => e
      Rails.logger.warn("Airwallex message not handled yet: #{e.message}")
      head :service_unavailable
    end
  end
end
