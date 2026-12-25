# After a sign-in with a password that didn't work: tells the person by email when the account is closed
# (Identity::ClosedSignIn). It is queued for every address, so signing in does the same work in the same time whether
# or not there was an account. Quick: the email itself is another job.
class ClosedSignInJob < ApplicationJob
  self.log_arguments = false # the argument is an email address
  queue_with_priority AFTER_THE_OTHERS

  def perform(email) = Identity::ClosedSignIn.tell(email)
end
