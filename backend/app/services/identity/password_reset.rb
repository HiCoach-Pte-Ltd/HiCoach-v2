module Identity
  # Forgotten password (spec, "Forgotten password"): a code goes to the account's email (EmailCodes),
  # and that code with a new password sets it and signs the person in.
  #
  # Only an account that already has a password is sent a code. One made with Google or Apple gets
  # nothing, so a reset can't add a second way in to it. The exception is an account moved from v1 without its
  # password and with no Google or Apple linked: it has no way in yet, so a code may give it one (Q37). A closed
  # account's owner is told that it is closed (ClosedSignIn). Asking, and trying a code, look the same
  # for every email, with an account or without. A switched-off account (Access) is sent nothing
  # either, and can't set a password.
  module PasswordReset
    PURPOSE = "password_reset".freeze
    WRONG_CODE = EmailCodes::WRONG
    # For a new password only. A password set before, or moved from v1, works as it is.
    PASSWORD_MIN = 8
    PASSWORD_MAX_BYTES = 72 # bcrypt reads no further

    # The code or the new password was refused: `code` for apps, the message for people.
    class Refused < StandardError
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end

    # The work is left to a job, so the request does the same thing, in the same time, whether or
    # not the email has an account.
    def self.ask(email)
      PasswordResetCodeJob.perform_later(EmailCodes.normal(email))
    end

    # The job's work. The test server's sample people have made-up addresses (Emails.sample?).
    def self.send_code(email)
      user = Access.by_email(email)
      if user && resettable?(user) && !Access.refused?(user) && !Emails.sample?(user)
        EmailCodes.send_to(user.email, purpose: PURPOSE, name: user.name)
      else
        EmailCodes.decoy(email, purpose: PURPOSE)
        ClosedSignIn.tell(email)
      end
    end

    def self.resettable?(user)
      user.encrypted_password.present? || (user.google_uid.nil? && user.apple_uid.nil? && user.moved_from_v1?)
    end

    # Sets the password and returns the user, or raises Refused. Every token the person had stops
    # working, and a chat open on another phone hears nothing more; the student pages' cookie stops
    # with the password (Web::BaseController). The account's address is then told the password changed. An account switched off after its code was sent
    # raises Access::Refused: the code is spent and the password stays as it was. place: where it was done, for the
    # security log (SecurityEvent::PLACES).
    def self.finish(email:, code:, password:, place:)
      check_new!(password)

      user = User.transaction do
        next unless EmailCodes.redeem(email, code, purpose: PURPOSE)

        user = Access.by_email(email) or next
        found_by = user.email
        # Staff moved the account to another email (Admin::EmailChanges), or a parent took the login over (ParentTakesOver), in
        # the same moment: it isn't this address's any more.
        next unless user.lock!.email == found_by
        next user if Access.refused?(user)

        # Only the password is checked (above). A moved account that breaks some other rule can still reset.
        user.password = password
        user.save!(validate: false)
        user.allowlisted_jwts.end_all
        SecurityEvent.create!(user: user, kind: "password_changed", way: "password_reset", place: place)
        user
      end
      raise Refused.new("invalid_code", WRONG_CODE) unless user

      Access.check!(user)
      cut_live(user)
      tell(user)
      user
    end

    # Refused for a new password that is too short or too long.
    def self.check_new!(password)
      raise Refused.new("invalid_password", "Use a password of #{PASSWORD_MIN} characters or more.") if password.length < PASSWORD_MIN
      raise Refused.new("invalid_password", "That password is too long. Use a shorter one.") if password.bytesize > PASSWORD_MAX_BYTES
    end

    # Closes the chats open in the sign-ins that just ended. What ended them already stands, so one that can't be
    # closed is reported and stops nothing.
    def self.cut_live(user)
      Chat::Live.cut(user)
    rescue StandardError => e
      Rails.error.report(e, handled: true)
    end

    # The "password was changed" email. with_code: false when the old password was typed (ChangePassword). The new
    # password already stands, so a queue that can't take the email must not turn it into an error: the failure is logged.
    def self.tell(user, with_code: true)
      CodeMailer.password_changed(user, with_code: with_code).deliver_later if Emails.on? && !Emails.sample?(user)
    rescue StandardError => e
      Rails.logger.error("PasswordReset: the password-changed email wasn't queued (#{e.class})")
    end
    private_class_method :resettable?
  end
end
