# A one-time code emailed to an address for a named purpose: "password_reset", and "sign_in_google"
# and "sign_in_apple" for a moved account opened from a Google or Apple sign-in (Identity::SignInCode),
# "old_account" for a student with two accounts (Identity::OldAccountCode), and "parent_email" for a parent's own address
# (Identity::ParentTakesOver).
#
# The code is 8 digits from SecureRandom, lasts 15 minutes and works once. Only its HMAC under the
# app's secret is kept, one row per address and purpose, so a new code replaces the one before. Five
# wrong tries burn it. The code is never logged and never a job's argument. Who may be sent a code,
# and how often, is the caller's rule (Identity::PasswordReset, Identity::SignInCode, EmailCodeLimits).
module EmailCodes
  DIGITS = 8
  LASTS = 15.minutes
  WRONG_TRIES = 5
  # The newest first: with two emails in the inbox, "Ask for a new one" alone made the second one worthless too.
  WRONG = "That code is not right or has run out. Type the one from the newest email, or ask for a new one.".freeze

  # What each purpose's email says. A new purpose adds a line here.
  PURPOSES = {
    "password_reset" => { subject: "Your code to set a new HiCoach password",
                          line: "Here is your code to set a new HiCoach password." },
    "sign_in_google" => { subject: "Your code to sign in to HiCoach with Google",
                          line: "Here is your code to finish signing in to HiCoach with Google. Once it is typed in, " \
                                "that Google account opens your HiCoach account every time." },
    "sign_in_apple" => { subject: "Your code to sign in to HiCoach with Apple",
                         line: "Here is your code to finish signing in to HiCoach with Apple. Once it is typed in, " \
                               "that Apple account opens your HiCoach account every time." },
    "old_account" => { subject: "Your code to use your HiCoach account with your new email",
                       line: "You asked HiCoach to open your account, with your lessons and credit, with the email you use now, %<new_email>s. Sign in with that " \
                             "email on #{WebAddress.shown(WebAddress.url('account/earlier'))} and type this code there. This email address then no longer opens it. Isn't %<new_email>s yours? Don't type or give the code to anybody." },
    "parent_email" => { subject: "Your code to take over your child's HiCoach account",
                        line: "Here is your code to take over your child's HiCoach account. Once it is typed in, you sign in to " \
                              "that account with this email address." }
  }.freeze

  # How an address is kept and looked up: every caller's " Lisa@Example.SG " is lisa@example.sg here.
  def self.normal(email) = email.to_s.strip.downcase.first(254)

  # Emails a new code to the address. Where email is off (Emails.on?) no code is made.
  # Call it from a job, never from a web request: it talks to the mail server.
  #
  # The code is saved first, on its own, and the email leaves afterwards with no transaction open. A
  # try at a code never waits for the mail server, and a send that fails leaves a row no email matches,
  # as an address that is sent nothing has (decoy). The next send makes a new code.
  # said: what the purpose's line leaves open.
  def self.send_to(email, purpose:, name:, now: Time.current, **said)
    return unless Emails.on?

    code = SecureRandom.random_number(10**DIGITS).to_s.rjust(DIGITS, "0")
    keep(purpose, email, code, now)
    # At debug level Rails writes a whole email to the log as it leaves, and this one holds the code.
    Rails.logger.silence { CodeMailer.code(email, name, code, PURPOSES.fetch(purpose).transform_values { format(_1, said) }, now + LASTS).deliver_now }
  end

  # Whether the job that was to send a code sat in the queue for longer than a code lasts, because the jobs had stopped.
  # Whoever asked has given up or asked again, and a code nobody waits for reads as if somebody else tried their account
  # (Recommended: Claude's choice, 24 Dec 2026). Counted from when this try was due, so its own retries aren't late.
  def self.waited_too_long?(job, now: Time.current)
    due_at = job.scheduled_at || job.enqueued_at
    due_at.present? && due_at < now - LASTS
  end

  # For an address that is sent nothing: a row no code matches. Trying a code against it is the same
  # work, in the same time, as against a real one, so the try doesn't show who was sent a code.
  def self.decoy(email, purpose:, now: Time.current)
    keep(purpose, email, SecureRandom.hex, now) if Emails.on?
  end

  # True when this is the live code for the address and purpose. A code that is redeemed is gone;
  # a wrong try counts against it. Whatever was copied along with the digits doesn't count. Inside a caller's
  # transaction, a rollback undoes both. With a block, a right code is redeemed only when the block says so: otherwise it
  # stays good, and the try counts like a wrong one.
  def self.redeem(email, code, purpose:, now: Time.current)
    email = normal(email)
    code = code.gsub(/\D/, "")
    EmailCode.transaction do
      row = EmailCode.lock.find_by(purpose: purpose, email: email)
      next false unless row && row.expires_at > now && row.wrong_tries < WRONG_TRIES

      if ActiveSupport::SecurityUtils.secure_compare(row.code_digest, digest(purpose, email, code)) && (!block_given? || yield)
        row.destroy!
        true
      else
        row.increment!(:wrong_tries)
        false
      end
    end
  end

  # Codes that ran out are deleted once a day (config/recurring.yml), with the addresses they were for.
  def self.sweep(now: Time.current)
    Disposal.record!({ email_codes: EmailCode.where(expires_at: ...now).delete_all }, at: now)
  end

  def self.keep(purpose, email, code, now)
    email = normal(email)
    EmailCode.upsert({ purpose: purpose, email: email, code_digest: digest(purpose, email, code),
                       expires_at: now + LASTS, wrong_tries: 0 }, unique_by: %i[purpose email])
  end
  private_class_method :keep

  def self.digest(purpose, email, code)
    key = Rails.application.key_generator.generate_key("email codes")
    OpenSSL::HMAC.hexdigest("SHA256", key, "#{purpose}:#{email}:#{code}")
  end
  private_class_method :digest
end
