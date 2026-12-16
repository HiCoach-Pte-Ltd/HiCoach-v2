module Admin
  # Staff switch a whole account off, and on again (spec, "Accounts that are switched off"). While it
  # is off, Identity::Access refuses it at every door, and every sign-in it had is ended for good:
  # switched on again, the person signs in afresh. Switching off also cancels what the account has
  # booked, free, and nothing is charged while it is off (SwitchedOff); the people on the other side
  # of those lessons are told in the app. The account is off even when part of that can't be done
  # at once: SwitchedOff keeps trying. Credit and money it already has stay. Switching on again
  # brings none of it back. Switching off needs a typed reason; switching on doesn't. Each is
  # recorded (AccountSwitch). The person whose account it is gets no notification.
  module AccountSwitches
    def self.off(user, reason:, by:, now:)
      reason = reason.to_s.strip
      raise Refused, "You can't switch off your own account." if user.id == by.id
      raise Refused, "Write why #{user.name}'s account is switched off." if reason.empty?
      raise Refused, "Keep the reason under #{AccountSwitch::NOTE_MAX} characters." if reason.length > AccountSwitch::NOTE_MAX

      # The switch on its own, committed before anything the account has is closed: staff who must
      # stop an account now are never held up by one booking that can't be cancelled. The row is
      # locked FOR NO KEY UPDATE, which is all a change to its columns needs: a booking's new lesson
      # points at this row (a foreign key's share lock) and isn't made to wait. No coach's lock is
      # held here, so this can't deadlock with a booking.
      user.with_lock("FOR NO KEY UPDATE") do
        raise Refused, "#{user.name}'s account is already switched off." if Identity::Access.refused?(user)

        # Not `update!`: an account moved from v1 that breaks some newer rule can still be switched off.
        user.update_columns(switched_off_at: now, sign_ins_ended_at: now, updated_at: now)
        # Every sign-in the account has ends for good: the app's tokens are deleted here, and a
        # browser's sign-in is older than sign_ins_ended_at (Identity::Access.stamp). Switching on
        # again revives none of them.
        user.allowlisted_jwts.delete_all
        AccountSwitch.create!(user: user, staff: by, action: "switched_off", note: reason, created_at: now)
      end
      # An app that has a chat open is cut off now; everything else is refused at its next request.
      # If that can't be done it is reported, and the closing below still runs.
      begin
        Chat::Live.cut(user)
      rescue StandardError => e
        Rails.error.report(e, handled: true)
      end
      # What it has booked is closed now, each record on its own. What can't be closed, or is booked
      # in this very moment, is closed by the sweep that runs every minute (SwitchedOff.sweep).
      SwitchedOff.close(user, now: now)
      user
    end

    def self.on(user, by:, now:)
      user.with_lock do
        raise Refused, "#{user.name}'s account isn't switched off." unless Identity::Access.refused?(user)

        user.update_columns(switched_off_at: nil, updated_at: now)
        # A removed coach who comes back is a coach again: nothing more is paid back (CoachRemovals).
        CoachProfile.where(user_id: user.id).update_all(removed_at: nil)
        AccountSwitch.create!(user: user, staff: by, action: "switched_on", created_at: now)
      end
      user
    end
  end
end
