module Identity
  # The old app's students under 18 who have their own login (spec, "Sign-in"). The import marks them
  # (users.parent_needed), and the first sign-in asks for a parent before anything else, in the app and on
  # hicoach.app: the parent types an email of their own and the code sent to it (Joshua, Q87), gives their name,
  # chooses a password and ticks that they are 18 or over. The login is then the parent's and the student is a child under it.
  # Whoever paid still pays, so lessons, credit, the card and the chats stay.
  # Nothing of the student's opens it any more: every sign-in ends, this one too, the login has the parent's email, so
  # "Forgot password?" writes there, and its Google and Apple accounts are unlinked. The parent's own Google account with
  # that email opens it as any other login's does (SocialLogin).
  # Staff take the question away for someone it is wrong about (Admin::StudentsController).
  module ParentTakesOver
    PURPOSE = "parent_email".freeze
    ASK_EMAIL = "Type your own email address, like may@example.com.".freeze
    NO_EMAIL = "HiCoach can't send email right now. Try again later.".freeze
    # Said only to someone who typed the code sent there.
    TAKEN = "There is already a HiCoach account with that email. Use another email of yours, or message HiCoach.".freeze
    TICK_IT = "Tick that you're the parent and 18 or over.".freeze
    # The old one is the student's, who would still be able to sign in.
    SAME = "Choose a password that isn't the old one.".freeze
    # Said to an app that asks for anything else first.
    FIRST = "A parent takes this account over before anything else. Open HiCoach again to do that.".freeze

    # Every sign-in ended in the same moment.
    SIGNED_OUT = "You've been signed out, so nothing was changed. Sign in again.".freeze

    # What the question says, or nil when there is nothing to ask.
    def self.question(user)
      return unless user.parent_needed

      # A login moved without a name has only a stand-in for one.
      who = user.name_needed ? "the student" : user.name
      { title: "This becomes a parent's account",
        lines: [ "The old app says that #{who} is under 18. Only people of 18 and over have their own sign-in.",
                 "A parent takes this account over with an email of their own, and #{who} becomes a child under it. Lessons, credit and the card stay as they are. " \
                 "Every phone and browser is then signed out, and only the parent signs in again." ],
        email: "The parent's own, not the child's. HiCoach emails a code to it, and from then on you sign in with it.",
        new_password: "#{PasswordReset::PASSWORD_MIN} characters or more.#{' The old one stops working.' if user.password_set?}",
        tick: "I'm #{who}'s parent, and I'm 18 or over",
        help: { line: "Is something here not right? HiCoach can help.", label: WhatsappNumber::MESSAGE_HICOACH, url: WhatsappNumber.hicoach_url } }
    end

    # Emails a code to the parent's address, from a job. The answer is the same for an address that has an account.
    # Refused: invalid_email, email_off.
    def self.ask(user, email)
      email = EmailCodes.normal(email)
      raise Requests::Refused.new("invalid_email", ASK_EMAIL) unless email.match?(URI::MailTo::EMAIL_REGEXP) && email.include?(".")
      raise Requests::Refused.new("email_off", NO_EMAIL) unless Emails.on?

      ParentEmailCodeJob.perform_later(email) if user.parent_needed
      email
    end

    # The job's work. No name in it: the address is only typed so far, and may be a stranger's.
    def self.send_code(email)
      return EmailCodes.decoy(email, purpose: PURPOSE) if Emails.sample?(User.new(email: email))

      EmailCodes.send_to(email, purpose: PURPOSE, name: LessonLinks::Create::NEW_STUDENT)
    end

    # email, code: the parent's own, and the code sent to it. name: the parent's. adult: they ticked it. password: the
    # parent's new one. place: for the security log (SecurityEvent::PLACES). The answer is what to tell the parent, who is
    # signed out now, or nil when there was nothing to take over. Refused: parent_tick, invalid_name, invalid_password,
    # invalid_code, email_taken; Access::Refused when the sign-in it came from has ended meanwhile. The code is tried last, so only a code
    # that is right and an email that is taken cost one. The old password typed again leaves the code good, five times at most.
    def self.call(user, email:, code:, name:, adult:, password:, place:)
      signed_in = user.sign_ins_ended_at
      return unless user.reload.parent_needed
      raise Requests::Refused.new("parent_tick", TICK_IT) unless adult

      name = User.given_name(name)
      PasswordReset.check_new!(password.to_s)

      email = EmailCodes.normal(email)
      # Before the lock's transaction: a wrong try has to stay counted (EmailCodes). The old password is looked at once the
      # code is right.
      same = false
      right = EmailCodes.redeem(email, code.to_s, purpose: PURPOSE) { !(same = user.password_set? && user.valid_password?(password.to_s)) }
      raise PasswordReset::Refused.new("invalid_password", SAME) if same
      raise PasswordReset::Refused.new("invalid_code", EmailCodes::WRONG) unless right

      was = nil
      notice = User.transaction do
        # A "Forgot password?" code sent before is the student's, also when the address stays. Before the login is
        # locked, as PasswordReset.finish takes the two: the other way round each could wait for the other.
        # Not a code for a Google or Apple sign-in: SignInCode.finish locks the login first, and with nothing kept to link
        # that code opens nothing any more.
        EmailCode.where(email: EmailCodes.normal(user.email), purpose: PasswordReset::PURPOSE).delete_all
        next unless user.lock!.parent_needed

        # Closed, switched off or signed out everywhere in the same moment: whoever pressed may not have the account now.
        Access.check!(user)
        raise Access::Refused, SIGNED_OUT unless user.sign_ins_ended_at == signed_in
        raise Requests::Refused.new("email_taken", TAKEN) if taken?(user, email)

        was = { email: user.email, name: user.name_needed ? LessonLinks::Create::NEW_STUDENT : user.name, sample: Emails.sample?(user) }
        user.assign_attributes(email: email, password: password, google_uid: nil, apple_uid: nil, v1_google_uid: nil, v1_apple_uid: nil,
                               # The warning that an unused account closes went to the old address (Inactive).
                               inactive_told_at: nil,
                               # The student stopped the reminder emails, not the parent.
                               reminder_emails_stopped_at: nil)
        SecurityEvent.create!(user: user, kind: "password_changed", way: "parent", place: place)
        if (child = Learner.find_by(user: user))
          child.update!(user: nil)
          GuardianLink.find_or_create_by!(parent: user, learner: child)
        end
        nameless = user.name_needed
        user.update!(name: name, name_needed: false, parent_needed: false, roles: user.roles - [ "student" ] | [ "parent" ])
        Access.sign_out_everywhere!(user, now: Time.current)
        AccountJoin.email_changed(user, by: user, now: Time.current)
        [ "This is #{name}'s account now, and everyone is signed out.",
          "Sign in with #{email} and the new password to go on.",
          ('Then give your child their name, under "Your children".' if nameless) ].compact.join(" ")
      end
      let_go(user, was) if notice
      notice
    rescue PasswordReset::Refused => e
      raise Requests::Refused.new(e.code, e.message)
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
      raise if e.is_a?(ActiveRecord::RecordInvalid) && !user.errors.of_kind?(:email, :taken)

      # Somebody signed up with it in the same moment.
      raise Requests::Refused.new("email_taken", TAKEN)
    end

    # Not by an account that was joined to this one (Admin::OldAccounts): its email was this family's own.
    def self.taken?(user, email)
      Access.found.where.not(id: [ user.id, *AccountJoin.moved.where(first: user).pluck(:second_id) ]).exists?(email: email)
    end

    # What the student still has outside the login. The login is the parent's by now, so one that fails is reported and stops nothing.
    def self.let_go(user, was)
      report(user) { Chat::Live.cut(user) }
      # The address it had is told, in case somebody else holds the student's phone. Not one the parent goes on with.
      report(user) { CodeMailer.parent_took_over(was[:email], was[:name]).deliver_later } if Emails.on? && !was[:sample] && was[:email] != user.email
      # A Google Calendar under another address is the student's: the lessons leave it, and no more are written there.
      stale = user.calendar_connections.google.where.not("lower(google_account) = ?", user.email)
      report(user) { GoogleCalendar::Disconnect.new(user).call(stale) } if stale.exists?
      report(user) { AppleLinks.end_all(user) }
    end

    def self.report(user)
      yield
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { parent_took_over: "User #{user.id}" })
    end
    private_class_method :let_go, :report
  end
end
