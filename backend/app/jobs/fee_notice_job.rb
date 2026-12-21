# Tells every coach of a change to HiCoach's fee, or of one called off (Fees::Told). Queued when staff save
# or cancel the change. Run twice, it tells each coach once.
class FeeNoticeJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 5 do |job, error|
    Rails.error.report(error, handled: true, context: { fee_id: job.arguments.first, kind: job.arguments.second })
  end

  def perform(fee_id, kind) = Fees::Told.send_for(Fee.find(fee_id), kind)
end
