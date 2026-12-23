# The credit for weather of a lesson whose money came, or didn't, that couldn't be settled at once
# (Credits::AfterPayment.follow): tried again, 5 tries over a few minutes. Running it twice gives nothing twice.
class WeatherCreditJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 5

  def perform(lesson_id) = Credits::AfterPayment.settle(lesson_id)
end
