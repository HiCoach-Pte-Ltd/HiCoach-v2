# Makes and emails a forgotten-password code. Queued for every code request, whatever the email,
# with the email as its only argument: the code is made here and never sits in the queue.
class PasswordResetCodeJob < ApplicationJob
  queue_as :default
  # Keeps requested emails (which may be anyone's) out of the logs.
  self.log_arguments = false

  def perform(email)
    Identity::PasswordReset.issue_code(email)
  end
end
