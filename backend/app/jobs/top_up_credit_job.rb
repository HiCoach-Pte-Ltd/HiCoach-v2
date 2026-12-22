# Credit that arrived and couldn't be given to the lessons already booked (Credits::TopUp.attempt): tried
# again, 5 tries over a few minutes. Running it twice reserves nothing twice. When the last try fails too,
# the job fails, and those lessons use the credit at their end.
class TopUpCreditJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 5
  # The credit is gone since: nothing to give out.
  discard_on ActiveJob::DeserializationError

  # whose: the batch of credit, package purchase or lesson that says whose credit it is.
  def perform(whose) = Credits::TopUp.call(whose)
end
