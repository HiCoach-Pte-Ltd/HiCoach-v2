module Admin
  # Staff change the sign-in email of an account (question P54, waits for Joshua). Somebody who signs
  # in only with Google and loses that account can't reach their lessons or paid credit, because
  # nothing lets them change the email themselves. Staff may change it after proof, with a record
  # (EmailChange) and an email to the old address, so the real owner is told if the change wasn't
  # theirs.
  #
  # What proof staff ask for is Joshua's to say (P54), so this records a typed note and leaves the
  # proof policy open. Cautiously, only staff who approve payouts may do it, because it reaches an
  # account's lessons and paid credit; Joshua can widen that.
  module EmailChanges
    def self.change(user, to:, reason:, by:, now:)
      to = to.to_s.strip
      reason = reason.to_s.strip

      raise Refused, "Only staff named to approve payouts can change a sign-in email." unless StaffMember.approves_payouts?(by)
      raise Refused.new("Write how you checked this is the account's owner.", field: :reason) if reason.empty?
      raise Refused.new("Keep the note under #{EmailChange::NOTE_MAX} characters.", field: :reason) if reason.length > EmailChange::NOTE_MAX
      raise Refused.new("Type the new email.", field: :email) if to.empty?
      raise Refused.new("That doesn't look like an email.", field: :email) unless to.match?(URI::MailTo::EMAIL_REGEXP)

      user.with_lock do
        raise Refused, "#{user.name}'s account is closed, so its email can't be changed." if Identity::Access.closed?(user)
        from = user.email
        raise Refused.new("That is already the account's email.", field: :email) if to.casecmp?(from)
        raise Refused.new("Another account already uses that email.", field: :email) if User.where.not(id: user.id).exists?([ "lower(email) = lower(?)", to ])

        user.update!(email: to)
        EmailChange.create!(user: user, staff: by, from_email: from, to_email: user.email, note: reason, created_at: now)
        AccountMailer.email_changed(from, user.name).deliver_later
      end
      user
    end
  end
end
