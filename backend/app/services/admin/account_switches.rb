module Admin
  # Staff switch a whole account off, and on again (spec, "Accounts that are switched off"). While it
  # is off, Identity::Access refuses it at every door, and every sign-in it had is ended for good:
  # switched on again, the person signs in afresh. Switching off also cancels what the account has
  # booked, free, and nothing is charged while it is off (SwitchedOff); the people on the other side
  # of those lessons are told in the app. The account is off even when part of that can't be done
  # at once: SwitchedOff keeps trying. Credit and money it already has stay. Switching on again
  # brings none of it back. Switching off needs a typed reason; switching on doesn't. Each is
  # recorded (AccountSwitch). The person whose account it is gets no notification, but for one: switched
  # on again, that Apple Calendar is off, if it was on before.
  # Someone who approves payouts is switched off only by another who does, as they are taken off the
  # staff list (StaffList), so nobody else can shut an approver out of the panel.
  module AccountSwitches
    # A block runs once the account is off, before anything it has is closed (CoachRemovals.remove).
    def self.off(user, reason:, by:, now:)
      reason = reason.to_s.strip
      raise Refused, "You can't switch off your own account." if user.id == by.id
      raise Refused, approver_line(user) unless may_switch_off?(user, by: by)
      raise Refused.new("Write why #{user.name}'s account is switched off.", field: :reason) if reason.empty?
      raise Refused.new("Keep the reason under #{AccountSwitch::NOTE_MAX} characters.", field: :reason) if reason.length > AccountSwitch::NOTE_MAX

      # The switch on its own, committed before anything the account has is closed: staff who must
      # stop an account now are never held up by one booking that can't be cancelled. The row is
      # locked FOR NO KEY UPDATE, which is all a change to its columns needs: a booking's new lesson
      # points at this row (a foreign key's share lock) and isn't made to wait. No coach's lock is
      # held here, so this can't deadlock with a booking.
      user.with_lock("FOR NO KEY UPDATE") do
        raise Refused, closed(user) if Identity::Access.closed?(user)
        raise Refused, "#{user.name}'s account is already switched off." if Identity::Access.refused?(user)

        # Every sign-in the account has ends for good, and Apple Calendar with the iPhone's. Switching on again revives none of them.
        apple = user.calendar_connections.iphone.exists?
        Identity::Access.shut!(user, :switched_off_at, now: now)
        AccountSwitch.create!(user: user, staff: by, action: "switched_off", note: reason, apple_calendar_was_on: apple, created_at: now)
      end
      yield if block_given?
      SwitchedOff.follow(user, now: now)
      user
    end

    # For a lost phone: every sign-in ends, and nothing else changes. A person who signs in with Google or Apple
    # only has no password to change, which is what ends the sign-ins of the others. The person is emailed.
    def self.sign_out(user, by:, now:)
      emailed = calendar_stopped = false
      user.with_lock("FOR NO KEY UPDATE") do
        raise Refused, "You can't sign yourself out on every phone here. Another staff member can." if user.id == by.id
        raise Refused, "#{user.name}'s account is #{Identity::Access.shut_how(user)}, so it is signed out already." if Identity::Access.refused?(user)

        emailed = emails_sign_out?(user)
        calendar_stopped = user.coach_profile.present? && user.calendar_connections.iphone.exists?
        Identity::Access.sign_out_everywhere!(user, now: now)
        AccountSwitch.create!(user: user, staff: by, action: "signed_out", created_at: now)
      end
      email_signed_out(user, now, calendar_stopped) if emailed
      Chat::Live.cut(user)
    end

    # Whether signing them out now emails them: not when nobody has signed in since the last time.
    def self.emails_sign_out?(user) = Emails.can_reach?(user) && Identity::Access.signed_in?(user)

    # They are signed out already, so a queue that can't take the email stops nothing.
    def self.email_signed_out(user, at, calendar_stopped)
      SignedOutMailer.signed_out(user, at, calendar_stopped: calendar_stopped).deliver_later
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { email_not_sent: "User #{user.id}, signed out on every phone" })
    end
    private_class_method :email_signed_out

    def self.may_switch_off?(user, by:) = !StaffMember.approves_payouts?(user) || StaffMember.approves_payouts?(by)

    def self.approver_line(user) = "#{user.name} approves payouts, so only someone else who does can switch off this account."

    # A closed account is never switched on here: its coach closed it themself, and what closing
    # deleted (the password, the photo) doesn't come back (Recommended: Claude's choice, 22 Dec 2026).
    def self.on(user, by:, now:)
      user.with_lock do
        raise Refused, closed(user) if Identity::Access.closed?(user)
        raise Refused, "#{user.name}'s account isn't switched off." unless Identity::Access.refused?(user)

        user.update_columns(switched_off_at: nil, updated_at: now)
        # A removed coach who comes back is a coach again: nothing more is paid back (CoachRemovals).
        CoachProfile.where(user_id: user.id).update_all(removed_at: nil)
        PhoneCalendars.tell_off(user) if calendar_was_on?(user)
        AccountSwitch.create!(user: user, staff: by, action: "switched_on", created_at: now)
      end
      # Their Google Calendar wasn't read while the account was off: what they were busy with may have changed.
      CalendarBusyJob.perform_later(user_id: user.id)
      user
    end

    # Whether Apple Calendar was on when the account was last switched off: they are told that it is off once it is on again.
    def self.calendar_was_on?(user) = !!AccountSwitch.where(user: user, action: "switched_off").order(:created_at).last&.apple_calendar_was_on

    def self.closed(user) = "#{user.name}'s account is closed, so it can't be switched off or on."
    private_class_method :closed
  end
end
