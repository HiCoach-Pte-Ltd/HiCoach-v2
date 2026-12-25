module Identity
  # A person closes their own account: a coach, a student or a parent (spec, "A coach who leaves" and
  # "A student or parent who leaves", built 22 Dec 2026). The one place that decides it. An account is
  # a login, and closing shuts the whole login (users.closed_at, Identity::Access), so a login that is
  # both a coach and a student or parent closes once, with both sides clear.
  #
  # Each side says what is outstanding on it, what closing does to it and what it holds outside the
  # database: Coach::CloseAccount and Student::CloseAccount. The student side is asked for every
  # login, since a coach who once booked a lesson for themself may owe for it.
  #
  # Decided by Joshua for a coach (21 Dec 2026): "if they have outstanding, they cannot close their
  # account". The same rule for a student or parent, and everything else here, is Recommended:
  # Claude's choice, 22 Dec 2026 (the spec lists each one), each on the side that moves no money.
  #
  # What is deleted at once is what docs/data-retention.md, "Closed accounts", point 1 names and
  # nothing more: here the password, the ways to sign in and the WhatsApp number (FORGOTTEN), the
  # sign-in tokens with their phones, and the calendar connection; each side adds its own (delete_outside).
  class CloseAccount
    # What the person types to confirm.
    WORD = "CLOSE".freeze
    NOTICE = "Your HiCoach account is closed.".freeze
    # docs/data-retention.md, "Closed accounts", points 2 and 3.
    KEPT = [
      "Your name and email stay on your lessons and money records for 7 years, because the law requires it. The people you had lessons or chats with still see your name there.",
      "Chat messages are deleted 2 years after they were sent.",
      "Reports, and blocks in your chats, are deleted 2 years after your account closes."
    ].freeze
    # What the person can and can't do afterwards.
    AFTER = [ "You are signed out on every phone and browser. This account can't be opened again.",
              "To come back later, sign in with Google or Apple and the same email: you start a new account with nothing in it." ].freeze
    # The page at hicoach.app/account/close before anyone has signed in (Recommended: Claude's choice, 24 Dec 2026):
    # the screen's own sentences (does), a coach's where theirs says more, and nothing docs/data-retention.md doesn't.
    SIGNED_OUT = {
      title: "Close your HiCoach account",
      line: "For students, parents and coaches.",
      how: { title: "How to close it",
             lines: [ "Sign in on this page. You don't need the app.",
                      "Finish anything the next page lists, such as a lesson still to come. A coach does that in the app.",
                      "Type #{WORD} and press \"Close my account\". It closes at once." ] },
      does: { title: "What closing does",
              lines: [ "A student's or parent's unused credit ends, and nothing is paid back. You see how much before you confirm. " \
                       "To ask about credit with a coach who can't be booked now, write to #{Emails::HELP} before you close.",
                       "Your photo, showcase video, WhatsApp number, Google or Apple sign-in, password and calendar connection are deleted at once.",
                       "If HiCoach still has money to give back to you, your WhatsApp number stays until that is done.",
                       "Your saved card is removed. The records of your payments stay.",
                       *AFTER ] },
      kept: { title: "What HiCoach keeps", lines: [ KEPT.first, "A coach's bank account, as its bank and last 4 digits, stays on the payout records.", *KEPT.drop(1) ] }
    }.freeze

    # What the login no longer needs once it is closed. The email stays on the records (Access.by_email).
    # The WhatsApp number stays while HiCoach still has money to give back
    # to them (Student::CloseAccount.to_be_paid): staff ask by it where to send the money, by PayNow for example.
    FORGOTTEN = %i[encrypted_password google_uid apple_uid v1_google_uid v1_apple_uid].freeze

    # One thing still outstanding: what it is, and where the person deals with it. address: the app's screen
    # that finishes it, as a notice's address is, or nil when no screen does (a wait, or HiCoach's answer).
    Item = Data.define(:code, :line, :where, :address) do
      def initialize(address: nil, **) = super
    end

    # Every hour (PackageCreditsJob), for the accounts their own people closed. What closing couldn't
    # delete at Google, in the bucket or at Airwallex is tried again, for the accounts that still hold
    # something there (one query finds them). Then each side's own work: money that has reached a
    # closed coach's wallet, and what staff must be told about a closed student.
    def self.sweep(now:)
      # Those closed before the WhatsApp number, the sign-in ids and a child's birth year went too, and those whose money has since gone back.
      forget(Access.closed)
      left_outside.find_each { new(_1, now: now).delete_outside }
      Coach::CloseAccount.sweep(now: now)
      Student::CloseAccount.sweep(now: now)
    end

    def self.forget(users)
      ::Children.forget_birth_years(users)
      # An account joined to the person's other one keeps its old Google and Apple ids until that one closes: they say
      # where the lessons are (AccountJoin).
      ways = users.where.not(id: AccountJoin.moved.where(first: User.where(closed_at: nil)).select(:second_id))
      FORGOTTEN.map { ways.where.not(_1 => nil) }.reduce(:or).update_all(FORGOTTEN.index_with(nil))
      users.where.not(whatsapp_number: nil).where.not(id: Student::CloseAccount.to_be_paid(users)).update_all(whatsapp_number: nil)
    end

    # The closed accounts that still have something outside the database.
    def self.left_outside
      closed = Access.closed
      files = CoachProfile.where.not(photo_key: nil).or(CoachProfile.where.not(video_key: nil))
      closed.where(id: CalendarConnection.select(:user_id)).or(closed.where(id: PaymentCard.permitted.select(:user_id)))
            .or(closed.where(id: files.select(:user_id)))
            .or(closed.where(id: Payments::LostPermissions.left(closed).select(:id)))
            .or(closed.where(id: AppleLinks.on? ? AppleLink.select(:user_id) : AppleLink.none.select(:user_id)))
    end

    # One part of what closing deletes outside the database, tried on its own: a failure is reported
    # with what it was about, and the rest is still tried.
    def self.attempt(user, **about)
      yield
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { closed_account: "User #{user.id}", **about })
    end

    # ends_credit: whether the app or page that asks can show what becomes of unused credit (Student::CloseAccount).
    def initialize(user, now: Time.current, ends_credit: false)
      @user = user
      @ends_credit = ends_credit
      @coach = user.coach_profile
      @now = now.in_time_zone
    end

    # The screen: what closing does, what is kept, and either what is outstanding or the word to type.
    # sign_in: the app's (an AllowlistedJwt); none in a browser.
    def call(sign_in: nil)
      items = outstanding
      credit = student_side.credit_lines if @ends_credit
      # Said again at the button: on a phone the credit's own lines are far above it.
      lost = student_side.lost if @ends_credit
      { title: "Close your account",
        does: { title: "What closing does", lines: does },
        own_events: own_events(sign_in),
        **(@ends_credit ? { credit: ({ title: "Your unused credit if you close", lines: credit } if credit.any?) } : {}),
        kept: { title: "What HiCoach keeps", lines: [ KEPT.first, *sides.filter_map(&:kept), *KEPT.drop(1) ] },
        outstanding: (if items.any?
                        { title: "Finish these first",
                          line: "You can close your account once nothing is outstanding.",
                          items: items.map(&:to_h) }
                      end),
        confirm: (if items.empty?
                    { word: WORD, label: "Type #{WORD} to confirm", button: "Close my account",
                      line: lost ? "Closing can't be undone, and you lose #{lost}." : "Closing can't be undone.", **(@ends_credit ? { credit: (seen(credit) if credit.any?) } : {}) }
                  end) }
    end

    # Closes the account. typed: the word the person typed. credit: confirm's own, which says what they read about their
    # unused credit; without it, unused credit stops the closing. Returns { notice }, said on the sign-in
    # screen. Raises Requests::Refused (close_word, close_outstanding, close_credit_changed), and Identity::Access::Refused
    # for an account that is already shut.
    def close!(typed, credit: nil)
      @ends_credit = credit.present?
      refuse("close_word", "Type #{WORD} to close your account.") unless typed.to_s.strip.casecmp?(WORD)

      # Asked before: a closed account can't be reached.
      shut(email: Emails.can_reach?(@user)) do
        Access.check!(@user)
        refuse("close_outstanding", "Something is still outstanding, so your account can't be closed yet.") unless clear?
        lines = student_side.credit_lines
        if @ends_credit && lines.any? && seen(lines) != credit
          refuse("close_credit_changed", "Your unused credit has changed. Read what becomes of it, then type #{WORD} again.")
        end
        @ended_credit = student_side.ended if @ends_credit
        true
      end
      { notice: NOTICE }
    end

    # Closes the account of a person who was emailed and still hasn't signed in (Inactive), unless they have by
    # now or something has become outstanding. Returns whether it closed.
    def close_inactive! = shut { !Access.refused?(@user) && Inactive.told?(@user) && clear? }

    # Closes an account staff switched off long ago (Inactive), unless it was switched on again meanwhile. Money in a
    # coach's wallet leaves it alone, as the retention policy says: closing would pay it out.
    def close_switched_off!
      shut { @user.switched_off_at.present? && !Access.closed?(@user) && clear? && !(@coach && ::Coach::Wallet.available_cents(@coach, @now).positive?) }
    end

    def clear? = outstanding.none?

    # What closing deletes outside the database (docs/data-retention.md, "Closed accounts", point 1),
    # once the closing is saved and with no lock held: the account is closed whatever happens here,
    # and sweep tries again what failed. HiCoach's access to the person's Google Calendar, their Sign in
    # with Apple (AppleLinks; nothing while it is off), then each side's own (a coach's photo and video, a student's saved card). The calendar's tokens are not
    # kept for another try: GoogleCalendar::Disconnect forgets them whatever Google answers, as the
    # policy's "at once" asks.
    def delete_outside
      self.class.attempt(@user, calendar: "Google") { GoogleCalendar::Disconnect.new(@user).call(now: @now) }
      # Whatever Google said, no calendar token is kept.
      self.class.attempt(@user, calendar: "tokens") { @user.calendar_connections.destroy_all }
      self.class.attempt(@user, sign_in: "Apple") { AppleLinks.end_all(@user) }
      sides.each(&:delete_outside)
    end

    private

    # Shuts the login and closes what is left on it, if the block says yes. Returns whether it did.
    # email: whether the person is emailed that it is closed.
    def shut(email: false)
      # The coaches' locks: a booking, a package bought, credit given back or a charge that is going through with one
      # of them is either seen here as outstanding, or finds the account closed (locked). A student has no lock of
      # their own: what they book in this very second with a coach they had nothing with is closed free by
      # SwitchedOff's sweep.
      closed = locked do
        @user.lock!("FOR NO KEY UPDATE")
        # As it is now (the lock read the user again, and the profile with it): a photo changed
        # while this request was on its way is the one to delete.
        @coach = @user.coach_profile
        @sides = nil
        next false unless yield

        sides.each(&:settle)
        Access.shut!(@user, :closed_at, now: @now)
        self.class.forget(User.where(id: [ @user.id, *AccountJoin.moved.where(first: @user).pluck(:second_id) ]))
      end
      return false unless closed

      # Closed already, so a queue that can't take the email must not turn it into an error.
      self.class.attempt(@user, email: "closed") { AccountClosedMailer.closed(@user, @now, @ended_credit).deliver_later } if email
      delete_outside
      # Open chat connections are cut, and what was still waiting for an answer is closed free
      # (SwitchedOff::Close): requests, links, waiting-list places, and anything booked in this very
      # second. Now, or by the sweep that runs every minute.
      SwitchedOff.follow(@user, now: @now)
      true
    end

    def sides
      @sides ||= [ (Coach::CloseAccount.new(@coach, now: @now) if @coach), Student::CloseAccount.new(@user, now: @now, ends_credit: @ends_credit) ].compact
    end

    def student_side = sides.last

    # Stands for these lines: the same only while each says the same.
    def seen(lines) = Digest::SHA256.hexdigest(lines.join("\n")).first(16)

    # Whether the login has student screens to speak of: any login that isn't a coach's alone.
    def student? = @coach.nil? || Sides.student?(@user)

    def does
      spoken = sides.select { student? || _1.is_a?(Coach::CloseAccount) }
      to_be_paid = Student::CloseAccount.to_be_paid(User.where(id: @user.id)).any?
      [ *spoken.flat_map(&:does),
        deleted_line(spoken, to_be_paid),
        ("HiCoach still has money to give back to you. Your WhatsApp number stays until that is done, and is then deleted." if to_be_paid && @user.whatsapp_number),
        *AFTER,
        ("You are on HiCoach's staff list: signing in to the admin panel starts a new account too." if StaffMember.active_user?(@user)) ].compact
    end

    # Only what the login has: somebody who signs in with Google or Apple has no password. Nil with nothing to name.
    def deleted_line(spoken, to_be_paid)
      deleted = [ *spoken.flat_map(&:deleted), ("WhatsApp number" if @user.whatsapp_number && !to_be_paid),
                  ("Google or Apple sign-in" if @user.google_uid || @user.apple_uid), ("password" if @user.encrypted_password.present?), ("calendar connection" if @user.calendar_connections.any?) ].compact
      "Your #{deleted.to_sentence(last_word_connector: ' and ')} #{deleted.one? ? 'is' : 'are'} deleted at once." if deleted.any?
    end

    # Beside what closing does, with Apple Calendar on: its HiCoach calendar goes from the iPhone, and events the
    # person added go with it. on_this_iphone: the app asks this phone whether there are any before saying so.
    def own_events(sign_in)
      iphone = @user.calendar_connections.iphone.order(:created_at).last
      return unless iphone

      { line: PhoneCalendars::Section::OWN_EVENTS_LINE,
        on_this_iphone: sign_in.present? && iphone.allowlisted_jwt_id == sign_in.id }
    end

    # Everything outstanding, the coach's side first. A login with both sides reads which screens
    # each one is on.
    def outstanding
      return sides.flat_map(&:outstanding) unless @coach && student?

      sides.flat_map { |side| side.outstanding.map { _1.with(where: "#{side.class::SCREENS}: #{_1.where}") } }
    end

    # Under the lock of the coach they are, and of every coach they have booked, bought from or paid by card (for a lesson
    # link they never confirmed, too), or whose lessons their own learner takes. What is outstanding is read one thing
    # at a time, and what gives credit or makes a charge is done under its coach's lock: it is either seen here, or finds
    # the account closed. So an hour of credit or an unpaid lesson can't come between two of the readings. Always in the
    # order of their ids, so two closings can't wait for each other.
    def locked
      own = Learner.where(user_id: @user.id).select(:id)
      booked, weekly, places = [ Lesson, RecurringSeries, GroupClassPlace ].map { _1.where(payer_id: @user.id).or(_1.where(learner_id: own)) }
      bought, credit = [ PackagePurchase, CreditBatch ].map { _1.where(payer_id: @user.id) }
      classes = GroupClass.where(id: places.select(:group_class_id))
      paid = Lesson.where(id: CardPayment.where(payer_id: @user.id).select(:lesson_id))
      ids = [ booked, weekly, classes, bought, credit, paid ].flat_map { _1.distinct.pluck(:coach_profile_id) }
      ActiveRecord::Base.transaction do
        # Transaction-level locks: each is held until the closing is saved.
        CoachProfile.where(id: [ @coach&.id, *ids ]).order(:id).each { |coach| CoachLock.with(coach) { coach } }
        yield
      end
    end

    def refuse(code, message) = raise(::Requests::Refused.new(code, message))
  end
end
