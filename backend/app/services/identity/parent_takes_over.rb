module Identity
  # The old app's students under 18 who have their own login (spec, "Sign-in"). The import marks them
  # (users.parent_needed), and the first sign-in asks for a parent before anything else, in the app and on
  # hicoach.app: the parent gives their name and ticks that they are 18 or over. The login is then the parent's
  # and the student is a child under it. Whoever paid still pays, so lessons, credit, the card and the chats stay.
  # The student is signed out: every sign-in of the login ends, this one too, and where it has a password the parent
  # chooses a new one. shortcut: the student's own Google or Apple account still opens the login, and "Forgot password?"
  # still writes to its email, until a login can change those.
  # Staff take the question away for someone it is wrong about (Admin::StudentsController).
  module ParentTakesOver
    TICK_IT = "Tick that you're the parent and 18 or over.".freeze
    # The old one is the student's, who would still be able to sign in.
    SAME = "Choose a password that isn't the old one.".freeze
    # Said to an app that asks for anything else first.
    FIRST = "A parent takes this account over before anything else. Open HiCoach again to do that.".freeze

    # What the question says, or nil when there is nothing to ask.
    def self.question(user)
      return unless user.parent_needed

      # A login moved without a name has only a stand-in for one.
      who = user.name_needed ? "the student" : user.name
      { title: "This becomes a parent's account",
        lines: [ "The old app says that #{who} is under 18. Only people of 18 and over have their own sign-in.",
                 "A parent takes this account over, and #{who} becomes a child under it. Lessons, credit and the card stay as they are. " \
                 "Every phone and browser is then signed out, and only the parent signs in again." ],
        new_password: user.password_set? ? "#{PasswordReset::PASSWORD_MIN} characters or more. The old one stops working." : nil,
        tick: "I'm #{who}'s parent, and I'm 18 or over",
        help: { line: "Is something here not right? HiCoach can help.", label: WhatsappNumber::MESSAGE_HICOACH, url: WhatsappNumber.hicoach_url } }
    end

    # name: the parent's. adult: they ticked it. password: the parent's new one, for a login that has a password.
    # place: for the security log (SecurityEvent::PLACES). The answer is what to tell the parent, who is signed out
    # now, or nil when there was nothing to take over. Refused: parent_tick, invalid_name, invalid_password.
    def self.call(user, name:, adult:, password:, place:)
      raise Requests::Refused.new("parent_tick", TICK_IT) unless adult

      name = User.given_name(name)
      notice = user.with_lock do
        next unless user.parent_needed

        if user.password_set?
          PasswordReset.check_new!(password.to_s)
          raise PasswordReset::Refused.new("invalid_password", SAME) if user.valid_password?(password.to_s)

          user.password = password
          SecurityEvent.create!(user: user, kind: "password_changed", way: "parent", place: place)
        end
        if (child = Learner.find_by(user: user))
          child.update!(user: nil)
          GuardianLink.find_or_create_by!(parent: user, learner: child)
        end
        nameless = user.name_needed
        user.update!(name: name, name_needed: false, parent_needed: false, roles: user.roles - [ "student" ] | [ "parent" ])
        Access.sign_out_everywhere!(user, now: Time.current)
        [ "This is #{name}'s account now, and everyone is signed out.",
          "Sign in #{user.password_set? ? 'with the new password' : 'again'} to go on.",
          ('Then give your child their name, under "Your children".' if nameless) ].compact.join(" ")
      end
      if notice
        PasswordReset.cut_live(user)
        PasswordReset.tell(user, with_code: false) if user.password_set?
      end
      notice
    rescue PasswordReset::Refused => e
      raise Requests::Refused.new(e.code, e.message)
    end
  end
end
