module Identity
  # Someone who closed their account and has forgotten it (docs/decisions-to-check.md, S107). The sign-in page says
  # "Email or password is not right." as for any address, because saying "closed" there would tell anyone who types an
  # address that it had an account. Only the inbox is told, so only its owner learns it.
  module ClosedSignIn
    # However often somebody types the address, its owner gets one email in this time.
    ONCE_IN = 1.day

    # A sign-in with this address was refused, whoever's it is. A queue that can't take the job must not change the
    # answer: it is reported.
    def self.refused(email)
      ClosedSignInJob.perform_later(EmailCodes.normal(email))
    rescue StandardError => e
      Rails.error.report(e, handled: true)
    end

    # The job's work: nothing, unless the address is only a closed account's. Not when its person has started again with
    # it (Q54), nor for an account staff had switched off before it was closed: that person can't start again (Access.found).
    def self.tell(email)
      return if Access.by_email(email)
      # Staff moved an open account away from this address: that person was told so, and has nothing to start again.
      return if EmailChange.joins(:user).merge(User.where(closed_at: nil)).exists?(from_email: EmailCodes.normal(email))

      user = Access.closed.order(closed_at: :desc).find_by(email: EmailCodes.normal(email))
      return unless user && Emails.on? && !Emails.sample?(user)
      return unless Rails.cache.write("closed_sign_in:#{user.id}", true, unless_exist: true, expires_in: ONCE_IN)

      ClosedMailer.closed(user).deliver_later
    end
  end
end
