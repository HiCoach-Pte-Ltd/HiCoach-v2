# Every hour while payments are on: Airwallex is asked where each dispute that isn't over stands (Payments::Chargeback).
# Its message says so at once; this is for a message that never arrived, which would leave money the bank took back in
# the coach's wallet for good.
#
# One that is over can be reopened (Airwallex, "How disputes work": American Express does it after a won one, on word from
# the cardholder), so those that ended in the last 90 days are asked about too, in the run after 4 am.
#
# Once Airwallex gives no answer, the rest wait for the next run, which takes them in another order (as in CardRefundsJob).
#
# shortcut: a dispute HiCoach never heard of isn't found. Read Airwallex's list of disputes when that happens.
class DisputesJob < ApplicationJob
  OVER_AT_HOUR = 4
  OVER_FOR = 90.days

  queue_as :default

  def perform
    return unless Payments.on?

    to_ask_about.pluck(:airwallex_id).shuffle.each do |id|
      Payments::Chargeback.new(id, now: Time.current).call
    rescue Payments::Unavailable => e
      Rails.logger.warn("DisputesJob: dispute #{id} left for the next run: #{e.message}")
      break if e.is_a?(Payments::OutOfReach)
    rescue StandardError => e
      # An answer that can't be read: the disputes after it are still asked about.
      Rails.error.report(e, handled: true, context: { dispute_not_asked_after: id })
    end
  end

  private

  # A dispute's row changes only when what Airwallex says does, so the last change of one that is over is its end.
  def to_ask_about
    return CardDispute.still_open unless Time.current.hour == OVER_AT_HOUR

    CardDispute.still_open.or(CardDispute.where(updated_at: OVER_FOR.ago..))
  end
end
