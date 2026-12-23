# Keeps what HiCoach needs to end a person's Sign in with Apple later (Identity::AppleLinks), after they have signed
# in, so the sign-in never waits for Apple. The code lasts 5 minutes, so it is tried again soon or not at all: the
# next sign-in brings a new one.
class AppleLinkJob < ApplicationJob
  self.log_arguments = false # the code from Apple

  limits_concurrency(**ONE_AT_A_TIME)
  retry_on(Identity::AppleLinks::Unavailable, wait: 30.seconds, attempts: 3) { |_job, error| Rails.error.report(error, handled: true) }

  def perform(user_id, client_id, code, redirect_uri) = Identity::AppleLinks.keep(user_id, client_id, code, redirect_uri)
end
