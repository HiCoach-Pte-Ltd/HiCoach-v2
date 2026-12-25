module Identity
  # The one rule for whether an account may be used at all (docs/requirements.md, "Accounts that are
  # switched off"). Every door asks here: each way of signing in, every request sent with a token or a
  # cookie handed out earlier, the live connection, and whether another person can book or be booked
  # with the account. Nothing else reads the columns below.
  #
  # An account is shut by HiCoach's staff (switched_off_at, Admin::AccountSwitches) or by the person
  # who closed it themself (closed_at, Identity::CloseAccount). Both are refused at every door. They
  # differ in what people are told (sentence, check_people!), and in what the person wrote for
  # others to read: a closed account's chats stay to be read (chats_hidden), and its reviews stay
  # without the name (reviews_hidden).
  #
  # What shutting does to the lessons the account has booked is SwitchedOff's; credit and money it
  # already has stay.
  module Access
    # The columns that shut an account while they hold a time.
    SHUT_BY = %i[switched_off_at closed_at].freeze

    # The apps know this one code: they sign the person out and show the sentence that comes with it.
    # A closed account answers with it too, and with its own sentence.
    CODE = "account_switched_off".freeze
    # Said only to someone who has shown the account is theirs: the right password, a sign-in Google
    # or Apple has checked, or a token or cookie given at an earlier sign-in.
    SWITCHED_OFF = "This account has been switched off. Write to #{Emails::HELP} if you think this is a mistake.".freeze
    # The same, for an account its own person closed (Recommended: Claude's choice, 22 Dec 2026).
    CLOSED = "This account has been closed. Write to #{Emails::HELP} if you have a question about it.".freeze
    # Said to a coach about one of their students.
    PERSON_SWITCHED_OFF = "This person's account is switched off.".freeze
    # The same, about a student who closed their own account (Recommended: Claude's choice, 22 Dec 2026).
    PERSON_CLOSED = "This person has closed their account.".freeze

    # The account can't be used: `code` for apps, the message for the person.
    class Refused < StandardError
      def initialize(message = SWITCHED_OFF) = super
      def code = CODE
    end

    def self.refused?(user) = SHUT_BY.any? { user[_1].present? }

    # Closed by the person themself, not switched off by staff.
    def self.closed?(user) = user.closed_at.present?

    # How it was shut, for a sentence: "Ann's account is switched off".
    def self.shut_how(user) = closed?(user) ? "closed" : "switched off"

    # What a shut account's own person is told. An account that was joined to their other one (Admin::OldAccounts) wasn't
    # closed by them: they hear how that one opens, with its email in part.
    def self.sentence(user)
      return SWITCHED_OFF unless closed?(user)

      into = AccountJoin.into(user) or return CLOSED
      ways = [ ("Google" if into.google_uid), ("Apple" if into.apple_uid), ("your password" if into.encrypted_password.present?) ].compact
      how = ways.any? ? "Sign in with #{ways.to_sentence(two_words_connector: ' or ', last_word_connector: ' or ')} there." : "Write to #{Emails::HELP} if you can't get in."
      forgot = " Press \"Forgot password?\" if you don't know it." if into.encrypted_password.present?
      "Your lessons and credit are on your account with the email #{OldAccountCode.masked(into.email)} now. #{how}#{forgot}"
    end

    # Every account that is shut now.
    def self.shut = SHUT_BY.map { User.where.not(_1 => nil) }.reduce(:or)

    # Every account its own person closed.
    def self.closed = User.where.not(closed_at: nil)

    # The accounts a sign-in can find. Not a closed one: its email stays on its records, and the same person may have
    # started again with it. But one that staff had switched off and HiCoach closed 3 years later (Inactive) is found,
    # and refused: that person can't start again. So is one that was joined to their other account (Admin::OldAccounts):
    # they hear which way opens that one, and get no new, empty account.
    def self.found = User.where(closed_at: nil).or(User.where.not(switched_off_at: nil)).or(User.where(id: AccountJoin.pointing.select(:second_id)))

    # The account an email signs in to, or nil. An open one comes first.
    def self.by_email(email) = found.order(User.arel_table[:closed_at].asc.nulls_first).find_by(email: email.to_s.strip.downcase)

    # Shuts the account by one of SHUT_BY and ends every sign-in it has, for good: the app's tokens
    # are deleted (and each one's phone with it), and a browser's sign-in is older than
    # sign_ins_ended_at (stamp). Call it holding a lock on the user's row. Not `update!`: an account
    # moved from v1 that breaks some newer rule can still be shut.
    def self.shut!(user, by, now:)
      user.update_columns(by => now, sign_ins_ended_at: now, updated_at: now)
      user.allowlisted_jwts.delete_all
    end

    # Ends every sign-in of an account that stays open: the person signs in again. Call it holding a lock on the
    # user's row. The live connections are the caller's to close (Chat::Live.cut), once this is saved.
    def self.sign_out_everywhere!(user, now:)
      user.update_columns(sign_ins_ended_at: now, updated_at: now)
      user.allowlisted_jwts.end_all
    end

    # Whether a phone or browser can be signed in to the account now. A browser's sign-in is only in its cookie, so any since
    # they were last all ended counts, also one its person has signed out of since. Never ended: any use at all.
    def self.signed_in?(user)
      return true if user.allowlisted_jwts.exists?(exp: Time.current..)

      ended_at = user.sign_ins_ended_at
      return true if user.last_seen_at && (ended_at.nil? || user.last_seen_at > ended_at)

      sign_ins = SecurityEvent.where(user: user, kind: "sign_in")
      (ended_at ? sign_ins.where("created_at > ?", ended_at) : sign_ins).exists?
    end

    # The same as refused?, read from the database now: one small query, for where money is about to move or a
    # job is about to act for the account. The user in hand may have been loaded before the account
    # was switched off: a job loads its batch first, and a request has the user it signed in with.
    # Uncached: a job, and a request, answer a query they have made before from memory until their
    # own connection writes, and the switch is thrown on another.
    def self.refused_now?(user) = User.uncached { shut.exists?(id: user.id) }

    # The user, or Refused. Call it only once the person has shown the account is theirs.
    def self.check!(user)
      raise Refused, sentence(user) if refused?(user)

      user
    end

    # The accounts whose chats their students can no longer open: the ones staff switched off. A coach
    # who closed their own account leaves the chats to be read (Joshua, 21 Dec 2026: "the chats stay
    # to read only"), and nobody can write in them (check_chat!).
    def self.chats_hidden = User.where.not(switched_off_at: nil)

    # Whether a student can still open their chat with this coach, to read it at least.
    def self.chat_kept?(coach_profile) = coach_profile.user.switched_off_at.nil?

    # The accounts whose reviews of coaches nobody is shown: the ones staff switched off. A student who
    # closed their own account leaves their reviews, without their name (Reviews::Shown).
    def self.reviews_hidden = chats_hidden

    # Whether other people can book this coach, reach their booking page or write to them: not while
    # the coach's own account is shut. To them the coach is then as one who doesn't exist.
    def self.bookable?(coach_profile) = !refused?(coach_profile.user)

    # For a coach about to do something new with other people (send a lesson or a package, accept a
    # request, write in a chat): Requests::Refused while the account of any of them is shut. One code
    # for the app, and the sentence for how it was shut.
    def self.check_people!(*users)
      shut = users.compact.select { refused?(_1) }
      return if shut.empty?

      raise Requests::Refused.new("person_switched_off", shut.all? { closed?(_1) } ? PERSON_CLOSED : PERSON_SWITCHED_OFF)
    end

    # The same for one of the coach's students: the learner and the person who pays.
    def self.check_student!(pair) = check_people!(pair.payer, pair.learner.user)

    # Whether check_student! would refuse them.
    def self.student_shut?(pair) = [ pair.payer, pair.learner.user ].compact.any? { refused?(_1) }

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
    # account's sign-ins are ended (switched off, closed, taken over by a parent, or signed out on all phones) and
    # doesn't change back, so switching on again revives no old sign-in. nil while none were ever ended.
    def self.stamp(user) = user.sign_ins_ended_at&.to_i
  end
end
