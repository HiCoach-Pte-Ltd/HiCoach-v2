module Admin
  # Staff switch a whole account off, and on again (spec, "Accounts that are switched off"). While it
  # is off, Identity::Access refuses it at every door, and every sign-in it had is ended for good:
  # switched on again, the person signs in afresh. Switching off also cancels what the account has
  # booked, free, and nothing is charged while it is off (SwitchedOff); the people on the other side
  # of those lessons are told in the app. Credit and money it already has stay. Switching on again
  # brings none of it back. Switching off needs a typed reason; switching on doesn't. Each is
  # recorded (AccountSwitch). The person whose account it is gets no notification.
  module AccountSwitches
    def self.off(user, reason:, by:, now:)
      reason = reason.to_s.strip
      raise Refused, "You can't switch off your own account." if user.id == by.id
      raise Refused, "Write why #{user.name}'s account is switched off." if reason.empty?
      raise Refused, "Keep the reason under #{AccountSwitch::NOTE_MAX} characters." if reason.length > AccountSwitch::NOTE_MAX

      User.transaction do
        # The coaches' locks before the login's row, the order a booking takes them in, and no coach's
        # lock after it: the other way round, a booking holding a coach's lock and waiting for this row
        # would deadlock with this. The row is locked FOR NO KEY UPDATE, which is all a change to its
        # columns needs: a booking's new lesson points at this row (a foreign key's share lock), and it
        # isn't made to wait for this.
        close = SwitchedOff::Close.new(user, now: now)
        close.lock_coaches
        user.lock!("FOR NO KEY UPDATE")
        raise Refused, "#{user.name}'s account is already switched off." if Identity::Access.refused?(user)

        # Not `update!`: an account moved from v1 that breaks some newer rule can still be switched off.
        user.update_columns(switched_off_at: now, sign_ins_ended_at: now, updated_at: now)
        # Every sign-in the account has ends for good: the app's tokens are deleted here, and a
        # browser's sign-in is older than sign_ins_ended_at (Identity::Access.stamp). Switching on
        # again revives none of them.
        user.allowlisted_jwts.delete_all
        AccountSwitch.create!(user: user, staff: by, action: "switched_off", note: reason, created_at: now)
        # In the same transaction: the account is never off with its lessons still to be charged.
        close.call
      end
      # A coach the account was first booked with in the moment between the locks above wasn't locked,
      # so that booking is closed now, with that coach's lock taken first and this row's let go.
      SwitchedOff.sweep(user, now: now)
      # An app that has a chat open is cut off now; everything else is refused at its next request.
      Chat::Live.cut(user)
      user
    end

    def self.on(user, by:, now:)
      user.with_lock do
        raise Refused, "#{user.name}'s account isn't switched off." unless Identity::Access.refused?(user)

        user.update_columns(switched_off_at: nil, updated_at: now)
        AccountSwitch.create!(user: user, staff: by, action: "switched_on", created_at: now)
      end
      user
    end
  end
end
