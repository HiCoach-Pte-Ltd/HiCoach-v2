module Identity
  # The one rule for whether an account may be used at all (docs/requirements.md, "Accounts that are
  # switched off"). Every door asks here: each way of signing in, every request sent with a token or a
  # cookie handed out earlier, the live connection, and whether another person can book or be booked
  # with the account. Nothing else reads the columns below.
  #
  # Switching an account off touches nothing it already has: its lessons, credit and money stay.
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

    # The user, or Refused. Call it only once the person has shown the account is theirs.
    def self.check!(user)
      raise Refused if refused?(user)

      user
    end

    # Whether other people can book this coach, or reach their booking page: not while the coach's own
    # account is shut. To them the coach is then as one who doesn't exist.
    def self.bookable?(coach_profile) = !refused?(coach_profile.user)

    # For a coach about to send a lesson or a package to one of their students: Requests::Refused
    # while the account of the learner or of the person who pays is shut.
    def self.check_student!(pair)
      return if [ pair.payer, pair.learner.user ].compact.none? { refused?(_1) }

      raise Requests::Refused.new("person_switched_off", PERSON_SWITCHED_OFF)
    end

    # The accounts that can be used, to narrow a query with: `CoachProfile.joins(:user).merge(Identity::Access.usable)`.
    def self.usable = User.where(SHUT_BY.index_with(nil))
  end
end
