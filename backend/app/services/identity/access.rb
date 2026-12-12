module Identity
  # The one rule for whether an account may be used at all (docs/requirements.md, "Accounts that are
  # switched off"). Every door asks here: each way of signing in, every request sent with a token or a
  # cookie handed out earlier, the live connection, and whether another person can book or be booked
  # with the account. Nothing else reads the columns below.
  #
  # What switching off does to the lessons the account has booked is SwitchedOff's; credit and money
  # it already has stay.
  module Access
    # The columns that shut an account while they hold a time. A "closed" account (built with account
    # closing) is one more name here.
    SHUT_BY = %i[switched_off_at].freeze

    CODE = "account_switched_off".freeze
    # Said only to someone who has shown the account is theirs: the right password, a sign-in Google
    # or Apple has checked, or a token or cookie given at an earlier sign-in.
    SWITCHED_OFF = "This account has been switched off. Write to HiCoach if you think this is a mistake.".freeze
    # Said to a coach about one of their students.
    PERSON_SWITCHED_OFF = "This person's account is switched off.".freeze

    # The account can't be used: `code` for apps, the message for the person.
    class Refused < StandardError
      def initialize(message = SWITCHED_OFF) = super
      def code = CODE
    end

    def self.refused?(user) = SHUT_BY.any? { user[_1].present? }

    # Every account that is shut now.
    def self.shut = SHUT_BY.map { User.where.not(_1 => nil) }.reduce(:or)

    # The same, read from the database now: one small query, for where money is about to move or a
    # job is about to act for the account. The user in hand may have been loaded before the account
    # was switched off: a job loads its batch first, and a request has the user it signed in with.
    # Uncached: a job, and a request, answer a query they have made before from memory until their
    # own connection writes, and the switch is thrown on another.
    def self.refused_now?(user) = User.uncached { shut.exists?(id: user.id) }

    # The user, or Refused. Call it only once the person has shown the account is theirs.
    def self.check!(user)
      raise Refused if refused?(user)

      user
    end

    # Whether other people can book this coach, reach their booking page or write to them: not while
    # the coach's own account is shut. To them the coach is then as one who doesn't exist.
    def self.bookable?(coach_profile) = !refused?(coach_profile.user)

    # For a coach about to do something new with other people (send a lesson or a package, accept a
    # request, write in a chat): Requests::Refused while the account of any of them is shut.
    def self.check_people!(*users)
      return if users.compact.none? { refused?(_1) }

      raise Requests::Refused.new("person_switched_off", PERSON_SWITCHED_OFF)
    end

    # The same for one of the coach's students: the learner and the person who pays.
    def self.check_student!(pair) = check_people!(pair.payer, pair.learner.user)

    # For a student about to do something new with a coach: Requests::Refused while the coach's
    # account is shut.
    def self.check_coach!(coach_profile)
      raise Requests::Refused.new("coach_off", Copy.refusal("coach_off")) unless bookable?(coach_profile)
    end

    # No card of a shut account is held or charged (Joshua, 12 Dec 2026: "Charges should no longer be
    # possible"). Everything that holds a card or takes money while the payer is away asks here first:
    # Payments::AccountOff while the payer's account is shut, as the database has it now
    # (refused_now?). Nothing for a lesson with no payer yet.
    def self.check_payer!(user)
      raise Payments::AccountOff if user && refused_now?(user)
    end

    # A new message or card in a chat, from side "coach" or "student": refused while the account on
    # the other side is shut, because nobody there can read it. What was written before stays.
    def self.check_chat!(conversation, side)
      case side
      when "coach" then check_people!(conversation.person)
      when "student" then check_coach!(conversation.coach_profile)
      end
    end

    # What a sign-in handed out earlier is checked against (a browser cookie): it changes when the
    # account is switched off and doesn't change back, so switching on again revives no old sign-in.
    # nil for an account that was never switched off here.
    def self.stamp(user) = user.sign_ins_ended_at&.to_i
  end
end
