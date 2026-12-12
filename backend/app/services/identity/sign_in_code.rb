module Identity
  # A Google or Apple sign-in that v2 has verified, whose uid v1 kept for one moved account with
  # another email (spec, "Google and Apple for accounts moved from v1"). The person confirms once
  # with a code sent to the account's email (EmailCodes); the uid is then linked and they are signed in.
  #
  # Holding the account's inbox is the proof, never the kept uid. The sign-in and the code are tied
  # together: the sign-in is handed back as a sealed note (`confirmation`) that names the provider,
  # the uid and the account, and a code is kept for that provider and that account's address. So a
  # code can only link the uid of the sign-in it was asked from.
  module SignInCode
    PROVIDERS = { "google" => "Google", "apple" => "Apple" }.freeze
    # How long after the Google or Apple sign-in a code can be asked for and typed.
    LASTS = 30.minutes
    APPLE_RELAY = "@privaterelay.appleid.com".freeze
    WRONG_CODE = "That code is not right or has run out. Ask for a new one.".freeze
    # The sign-in can't be finished: it is over 30 minutes old, or what it was waiting on has changed.
    START_AGAIN = "That sign-in has ended. Sign in with Google or Apple again.".freeze

    # The sign-in is not finished: a code from the account's email is needed first.
    class Needed < StandardError
      attr_reader :confirmation

      def initialize(confirmation)
        @confirmation = confirmation
        super("a code from the account's email is needed")
      end
    end

    # The code was refused: `code` for apps, the message for people.
    class Refused < StandardError
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end

    # A sign-in read back from its sealed note: `provider` is "google" or "apple".
    Pending = Data.define(:provider, :uid, :user) do
      def provider_name = PROVIDERS.fetch(provider)
      def uid_column = :"#{provider}_uid"
      def purpose = "sign_in_#{provider}"
    end

    # The note the app or the page holds between the sign-in and the code. Only this server can read
    # or make one.
    def self.seal(provider, uid, user)
      sealer.encrypt_and_sign([ provider, uid, user.id ], expires_in: LASTS)
    end

    # The sign-in a note stands for, or nil: not one of ours, run out, or no longer waiting.
    def self.open(confirmation)
      provider, uid, user_id = sealer.decrypt_and_verify(confirmation.to_s)
      user = User.find_by(id: user_id)
      Pending.new(provider, uid, user) if user && waiting?(user, provider, uid)
    rescue ActiveSupport::MessageEncryptor::InvalidMessage
      nil
    end

    # Whether a sign-in can still be finished: the account still has that uid kept for it and no uid
    # of this provider, and no account has the uid. Once the uid is linked a note is worth nothing:
    # the uid opens the account on its own, and a note never does. A sign-in that was waiting when
    # its account was switched off (Access) has ended too: signing in again says why.
    def self.waiting?(user, provider, uid)
      column = :"#{provider}_uid"
      user[:"v1_#{provider}_uid"] == uid && user[column].nil? && !Access.refused?(user) && !User.exists?(column => uid)
    end

    # Emails a code to the account's address, from a job (EmailCodes.send_to talks to the mail server).
    def self.ask(pending)
      SignInCodeJob.perform_later(pending.user.id, pending.provider)
    end

    # The job's work. Nothing goes to an account that has a uid of this provider by now, to one that
    # is switched off, or to the test server's sample people (Emails.sample?).
    def self.send_code(user_id, provider)
      user = User.find_by(id: user_id)
      return if user.nil? || user[:"#{provider}_uid"].present? || Access.refused?(user) || Emails.sample?(user)

      EmailCodes.send_to(user.email, purpose: "sign_in_#{provider}", name: Copy.first_name(user.name))
    end

    # Where the code went, for the person at the door. They hold a Google or Apple account that v1
    # tied to this HiCoach account, which is not proof it is theirs, so they are shown enough to know
    # which inbox to open and not the address: "l•••@e•••.sg". An Apple private address means nothing
    # to its owner, and every one has the same ending, so it is named instead.
    def self.hint(email)
      return "your Apple private email address" if email.end_with?(APPLE_RELAY)

      name, domain = email.split("@", 2)
      "#{name.first}•••@#{domain.first}•••#{domain[/\.[^.]+\z/]}"
    end

    # Links the uid and returns the user, or raises Refused. Nobody is signed in without a code
    # redeemed in this very call. Sent again after it worked, it is refused: the sign-in has ended.
    def self.finish(pending, code:)
      outcome = User.transaction do
        user = User.lock.find_by(id: pending.user.id)
        # Asked again under the lock: another request may have linked something since the note was read.
        next :ended unless user && waiting?(user, pending.provider, pending.uid)
        # Not raised from in here: a wrong try has to stay counted (EmailCodes).
        next :wrong unless EmailCodes.redeem(user.email, code.strip, purpose: pending.purpose)

        # Not `update!`: a moved account that breaks some newer rule can still sign in.
        user.update_columns(pending.uid_column => pending.uid, updated_at: Time.current)
        user
      end
      raise Refused.new("sign_in_again", START_AGAIN) if outcome == :ended
      raise Refused.new("invalid_code", WRONG_CODE) if outcome == :wrong

      outcome
    rescue ActiveRecord::RecordNotUnique
      # Another account took the uid in the same moment: the database's unique index has the last word.
      raise Refused.new("sign_in_again", START_AGAIN)
    end

    def self.sealer
      secret = Rails.application.key_generator.generate_key("sign-in codes", ActiveSupport::MessageEncryptor.key_len)
      ActiveSupport::MessageEncryptor.new(secret)
    end
    private_class_method :sealer
  end
end
