# Every hour while payments are on: Airwallex is asked where each dispute that isn't over stands (Payments::Chargeback).
# Its message says so at once; this is for a message that never arrived, which would leave money the bank took back in
# the coach's wallet for good.
#
# shortcut: a dispute HiCoach never heard of isn't found, and neither is one that was over and is taken further. Read
# Airwallex's list of disputes when that happens.
class DisputesJob < ApplicationJob
  queue_as :default

  def perform
    return unless Payments.on?

    CardDispute.not_over.pluck(:airwallex_id).each do |id|
      Payments::Chargeback.new(id, now: Time.current).call
    rescue Payments::Unavailable => e
      Rails.logger.warn("DisputesJob: dispute #{id} left for the next run: #{e.message}")
    rescue StandardError => e
      # An answer that can't be read: the disputes after it are still asked about.
      Rails.error.report(e, handled: true, context: { dispute_not_asked_after: id })
    end
  end
end
