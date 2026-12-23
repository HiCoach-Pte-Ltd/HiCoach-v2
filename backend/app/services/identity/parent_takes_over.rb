module Identity
  # The old app's students under 18 who have their own login (spec, "Sign-in"). The import marks them
  # (users.parent_needed), and the first sign-in asks for a parent before anything else, in the app and on
  # hicoach.app: the parent gives their name and ticks that they are 18 or over. The login is then the parent's
  # and the student is a child under it. Whoever paid still pays, so lessons, credit, the card and the chats stay.
  # Staff take the question away for someone it is wrong about (Admin::StudentsController).
  module ParentTakesOver
    TICK_IT = "Tick that you're the parent and 18 or over.".freeze

    # What the question says, or nil when there is nothing to ask.
    def self.question(user)
      return unless user.parent_needed

      { title: "This becomes a parent's account",
        lines: [ "The old app says that #{user.name} is under 18. Only people of 18 and over have their own sign-in.",
                 "A parent takes this account over, and #{user.name} becomes a student under it. Lessons, credit and the card stay as they are. " \
                 "After this, only the parent uses this sign-in." ],
        tick: "I'm #{user.name}'s parent, and I'm 18 or over",
        help: { line: "Is something here not right? HiCoach can help.", label: WhatsappNumber::MESSAGE_HICOACH, url: WhatsappNumber.hicoach_url } }
    end

    # name: the parent's. adult: they ticked it. Refused: parent_tick, invalid_name. Sent again it changes nothing.
    def self.call(user, name:, adult:)
      raise Requests::Refused.new("parent_tick", TICK_IT) unless adult

      name = User.given_name(name)
      user.with_lock do
        next unless user.parent_needed

        if (child = Learner.find_by(user: user))
          child.update!(user: nil)
          GuardianLink.find_or_create_by!(parent: user, learner: child)
        end
        user.update!(name: name, name_needed: false, parent_needed: false, roles: user.roles - [ "student" ] | [ "parent" ])
      end
      user
    end
  end
end
