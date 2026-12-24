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
  #   - every sign-in it had ends for good, as AccountSwitches.off ends them: the app's tokens, a
  #     browser's sign-in (sign_ins_ended_at) and a live chat. A thief on the old account is signed out;
  #   - a Google Calendar connected under the old address is disconnected, so the account's lessons
  #     stop being written, with their day, time and place, into the wrong person's calendar.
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

      user.with_lock do
        raise Refused, "#{user.name}'s account is closed, so its email can't be changed." if Identity::Access.closed?(user)
        from = user.email
        raise Refused.new("That is already the account's email.", field: :email) if to.casecmp?(from)
        # A closed account keeps its email but can never sign in again, so it doesn't hold the email
        # against a change. Once Q54 (#1554) lets a closed account's email be used again, the model
        # allows this save; until then the model's own uniqueness still refuses it, caught below so
        # the words stay clean rather than an error.
        taken = User.where.not(id: user.id).where.not(id: Identity::Access.closed.select(:id))
        raise Refused.new("Another account already uses that email.", field: :email) if taken.exists?([ "lower(email) = lower(?)", to ])

        user.email = to
        user.google_uid = user.apple_uid = user.v1_google_uid = user.v1_apple_uid = nil
        user.password = Devise.friendly_token(32)
        user.sign_ins_ended_at = now
        begin
          user.save!
        rescue ActiveRecord::RecordInvalid => e
          raise unless e.record.errors.of_kind?(:email, :taken)
          raise Refused.new("Another account already uses that email.", field: :email)
        end
        user.allowlisted_jwts.delete_all
        Chat::Live.cut(user)

        EmailChange.create!(user: user, staff: by, from_email: from, to_email: user.email, note: reason, created_at: now)
        AccountMailer.email_changed(from, user.name).deliver_later
      end

      # A lost Google account's calendar connection goes on receiving the account's lessons, with the
      # day, time and place, into the wrong person's Google Calendar. So its connection is ended as
      # "Disconnect" does (the lessons still to come leave, HiCoach gives up its access, no more are
      # written), outside the lock because that takes its own locks and reaches Google. A calendar
      # connected under the new address is the owner's own, so it is kept.
      stale = user.calendar_connections.google.where.not("lower(google_account) = lower(?)", to)
      GoogleCalendar::Disconnect.new(user).call(stale) if stale.exists?
      user
    end
  end
end
