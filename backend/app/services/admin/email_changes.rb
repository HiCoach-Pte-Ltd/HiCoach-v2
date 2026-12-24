module Admin
  # Staff change the sign-in email of an account (question P54, waits for Joshua). Somebody who signs
  # in only with Google and loses that account can't reach their lessons or paid credit, because
  # nothing lets them change the email themselves. Staff may change it after proof, with a record
  # (EmailChange) and an email to the old address, so the real owner is told if the change wasn't
  # theirs.
  #
  # What proof staff ask for is Joshua's to say (P54), so this records a typed note and leaves the
  # proof policy open. Cautiously, only staff who approve payouts may do it, because it reaches an
  # account's lessons and paid credit; Joshua can widen that. It won't touch a staff account, or a
  # staff-domain address: a staff sign-in is changed on the Staff page, not here.
  #
  # Changing the email alone would not do what P54 is for. Someone who signs in only with Google and
  # loses that account is matched to it by google_uid, not by the email, so the lost account would go
  # on signing in and the real owner still couldn't get in at the new address. So, in the one lock,
  # the account is handed over in full:
  #   - google_uid, apple_uid and the v1 ones are cleared, so the lost Google or Apple account no
  #     longer finds this account, and a fresh one can link to the new address (Identity::SocialLogin);
  #   - the password is set to a long random one, so there is a password for "Forgot password?" to
  #     reset (nothing is sent to an account with none) and no old password still opens it;
  #   - every sign-in it had ends for good, as "Sign out on all phones" ends them (Access.sign_out_everywhere!):
  #     the app's tokens, a browser's sign-in (sign_ins_ended_at) and a live chat. A thief on the old account is signed out;
  #   - the warning that an unused account closes, if one went to the old address, counts no more
  #     (Identity::Inactive): the new address gets its own, and 30 days from then.
  # And straight after it: a Google Calendar connected under the old address is disconnected, so the account's
  # lessons stop being written, with their day, time and place, into the wrong person's calendar, and HiCoach
  # gives up the lost account's Sign in with Apple (Identity::AppleLinks).
  # The owner then gets in with "Forgot password?" at the new address, and connects their own calendar.
  module EmailChanges
    def self.change(user, to:, reason:, by:, now:)
      to = to.to_s.strip
      reason = reason.to_s.strip

      raise Refused, "Only staff named to approve payouts can change a sign-in email." unless StaffMember.approves_payouts?(by)
      raise Refused.new("Write how you checked this is the account's owner.", field: :reason) if reason.empty?
      raise Refused.new("Keep the note under #{EmailChange::NOTE_MAX} characters.", field: :reason) if reason.length > EmailChange::NOTE_MAX
      raise Refused.new("Type the new email.", field: :email) if to.empty?
      raise Refused.new("That doesn't look like an email.", field: :email) unless to.match?(URI::MailTo::EMAIL_REGEXP)
      raise Refused, "You can't change your own sign-in email here." if user.id == by.id
      raise Refused, "#{user.name} is on the staff list, so change their sign-in on the Staff page, not here." if StaffMember.active_user?(user)
      raise Refused.new("A member's sign-in email can't be a @#{StaffMember.domain} address.", field: :email) if to.downcase.end_with?("@#{StaffMember.domain}")

      # The old address is told of every change, and the owner gets in with an emailed code: neither works without email.
      raise Refused, "HiCoach can't send email right now, so a sign-in email can't be changed." unless Emails.on?

      user.with_lock do
        # Nor that of one staff switched off: its old email and Google account would be free to start again with.
        raise Refused, "#{user.name}'s account is #{Identity::Access.shut_how(user)}, so its email can't be changed." if Identity::Access.refused?(user)
        from = user.email
        raise Refused.new("That is already the account's email.", field: :email) if to.casecmp?(from)
        # The email of an account its own person closed is free, as for someone who starts again with it (Q54). Not one
        # that staff had switched off before it closed: nobody starts again with that (Access.found).
        # Nor that of an account joined to this one, which was this person's own (OldAccounts).
        taken = Identity::Access.found.where.not(id: [ user.id, *AccountJoin.moved.where(first: user).pluck(:second_id) ])
        raise Refused.new("Another account already uses that email.", field: :email) if taken.exists?([ "lower(email) = lower(?)", to ])

        sample = Emails.sample?(user)
        user.email = to.downcase
        user.google_uid = user.apple_uid = user.v1_google_uid = user.v1_apple_uid = nil
        user.password = Devise.friendly_token(32)
        user.inactive_told_at = nil
        # Only the email is checked (above): an account moved from v1 that breaks some other rule can still be handed over.
        user.save!(validate: false)
        Identity::Access.sign_out_everywhere!(user, now: now)

        # A code typed from the inbox they lost moves nothing any more (OldAccounts).
        AccountJoin.open.where(first: user).or(AccountJoin.open.where(second: user)).update_all(stopped_at: now, ended_by_id: by.id)
        EmailChange.create!(user: user, staff: by, from_email: from, to_email: user.email, note: reason, created_at: now)
        AccountMailer.email_changed(from, user.name).deliver_later unless sample
      end
      let_go(user, to)
      user
    rescue ActiveRecord::RecordNotUnique
      # Somebody signed up with it in the same moment.
      raise Refused.new("Another account already uses that email.", field: :email)
    end

    # The live chat still open, and what the lost Google or Apple account has outside HiCoach's sign-in. The change is saved,
    # so one that fails is reported and stops nothing; what is left at Apple is tried again when the account closes.
    def self.let_go(user, to)
      report(user) { Chat::Live.cut(user) }
      # The calendar as "Disconnect" does it: the lessons still to come leave, and no more are written. One connected
      # under the new address is the owner's own, so it is kept.
      stale = user.calendar_connections.google.where.not("lower(google_account) = lower(?)", to)
      report(user) { GoogleCalendar::Disconnect.new(user).call(stale) } if stale.exists?
      report(user) { Identity::AppleLinks.end_all(user) }
    end

    def self.report(user)
      yield
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { email_changed: "User #{user.id}" })
    end
    private_class_method :let_go, :report
  end
end
