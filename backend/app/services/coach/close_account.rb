module Coach
  # A coach closes their own account (spec, "A coach who leaves", built 22 Dec 2026).
  #
  # Decided by Joshua:
  # - "if they have outstanding, they cannot close their account" (21 Dec 2026). Outstanding is unused
  #   package credit held by their students, upcoming confirmed lessons, and a wallet below zero
  #   (7 and 11 Dec 2026). A coach who wants to leave with credit outstanding asks HiCoach, and staff
  #   remove them (Admin::CoachRemovals).
  # - "A coach who closes their account with nothing outstanding: the profile and booking page are
  #   hidden at once, the chats stay to read only, and a wallet above zero is paid on the next Sunday
  #   as usual." (21 Dec 2026)
  #
  # The state is users.closed_at, one more way Identity::Access shuts an account, so every door that
  # refuses a switched-off account refuses a closed one. What is deleted at once is what
  # docs/data-retention.md, "Closed accounts", point 1 names and nothing more.
  #
  # Everything else here is Recommended: Claude's choice, 22 Dec 2026 (the spec lists each one):
  # the other things that count as outstanding (Outstanding below), all on the side that moves no
  # money: the coach is told what to finish and can't close yet.
  #
  # Paid "as usual" means through a withdrawal, which only the coach can ask for, and a closed coach
  # can't sign in. So closing asks for it (Coach::Withdraw), and pay_out asks again for money that
  # reaches a closed coach's wallet later.
  class CloseAccount
    # What the coach types to confirm.
    WORD = "CLOSE".freeze
    NOTICE = "Your HiCoach account is closed.".freeze
    # docs/data-retention.md, "Closed accounts", points 2 and 3.
    KEPT = [
      "Your name and email stay on your lessons and money records for 7 years, because the law requires it. They are used for nothing else.",
      "Chat messages are deleted 2 years after they were sent."
    ].freeze

    # One thing still outstanding: what it is, and where the coach deals with it.
    Item = Data.define(:code, :line, :where)

    # Money that reaches a closed coach's wallet later is paid as the rest was: a lesson a student
    # paid for late, a disputed payment the bank gave back, package credit that expired the day they
    # closed. PackageCreditsJob runs it every hour. A coach with nothing available, or no bank
    # account, is passed over.
    # shortcut: a few queries an hour for each closed coach, for good; when they are hundreds, pick
    # the coaches with an earning since their last withdrawal in one query.
    def self.pay_out(now:)
      CoachProfile.where(user_id: User.where.not(closed_at: nil).select(:id)).find_each do |coach|
        Withdraw.new(coach, now: now).call
      rescue ::Requests::Refused
        next
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { closed_coach_not_paid: "CoachProfile #{coach.id}" })
      end
    end

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @user = coach_profile.user
      @now = now.in_time_zone
    end

    # The screen: what closing does, what is kept, and either what is outstanding or the word to type.
    def call
      items = outstanding
      { title: "Close your account",
        does: { title: "What closing does", lines: does },
        kept: { title: "What HiCoach keeps", lines: KEPT },
        outstanding: (if items.any?
                        { title: "Finish these first",
                          line: "You can close your account once nothing is outstanding.",
                          items: items.map(&:to_h) }
                      end),
        confirm: (if items.empty?
                    { word: WORD, label: "Type #{WORD} to confirm", button: "Close my account",
                      line: "Closing can't be undone." }
                  end) }
    end

    # Closes the account. typed: the word the coach typed. Returns { notice }, said on the sign-in
    # screen. Raises Requests::Refused (close_word, close_outstanding), and Identity::Access::Refused
    # for an account that is already shut.
    def close!(typed)
      refuse("close_word", "Type #{WORD} to close your account.") unless typed.to_s.strip.casecmp?(WORD)

      files = nil
      # The coach's lock: a booking, a package bought or a charge that is going through is either seen
      # here as outstanding, or finds the account closed.
      CoachLock.with(@coach) do
        @user.lock!("FOR NO KEY UPDATE")
        Identity::Access.check!(@user)
        @available = nil
        refuse("close_outstanding", "Something is still outstanding, so your account can't be closed yet.") if outstanding.any?

        pay_wallet
        Identity::Access.shut!(@user, :closed_at, now: @now)
        files = delete_at_once
      end
      after_closing(files)
      { notice: NOTICE }
    end

    private

    def does
      [ "Your profile and booking page are hidden at once. Nobody can find you or book you.",
        "Your students can still read their chats with you. Nobody can send new messages.",
        wallet_line,
        "Your photo, showcase video, password and calendar connection are deleted at once.",
        "You are signed out on every phone and browser, and can't sign in again." ]
    end

    def available = @available ||= Wallet.available_cents(@coach, @now)

    # The Sunday a withdrawal made now is paid (Coach::Wallet.withdraw_on).
    def wallet_line
      return "Your wallet is empty, so nothing is paid out." unless available.positive?

      account = @coach.bank_accounts.current.first
      to = " to your #{account.line}" if account && Payments.on?
      "The #{Copy.money(available)} in your wallet is paid#{to} on #{Copy.day(Wallet.withdraw_on(@now) + 1)}, as usual."
    end

    # --- What is outstanding ---------------------------------------------------------------------
    #
    # Decided (Joshua, 7, 11 and 21 Dec 2026): credit, lessons and owed. weekly and classes are the
    # same words: a weekly lesson's weeks and a class with students are lessons to come. The rest is
    # Recommended: Claude's choice, 22 Dec 2026, each on the cautious side.
    def outstanding
      [ student_side, credit, lessons, weekly, classes, settling, requests, sent, deciding, owed, pending, payout, bank ].compact
    end

    # Closing shuts the whole login, and nothing is decided about a student or parent closing theirs
    # (their credit, their booked lessons, their saved card).
    def student_side
      return unless Identity::Sides.student?(@user)

      Item.new("student_side", "This account also has student screens, for lessons you booked for yourself or your child.",
               "An account like that can't be closed in the app yet. Write to HiCoach.")
    end

    def credit
      batches = CreditBatch.where(coach_profile: @coach).bookable(Credits.today(@now)).where("minutes > paid_back_minutes")
                           .includes(:payer, :credit_uses).select { _1.left_minutes.positive? }
      names = batches.map { _1.payer.name }.uniq.sort
      return if names.empty?

      shown = names.first(3) + (names.size > 3 ? [ "#{names.size - 3} more" ] : [])
      Item.new("credit", "#{some(names.size, 'student')} still #{names.one? ? 'has' : 'have'} unused credit with you: #{shown.to_sentence}.",
               "Students. To leave before the credit is used, write to HiCoach.")
    end

    def lessons
      count = Lesson.where(coach_profile: @coach, status: "confirmed").where("ends_at > ?", @now).count
      Item.new("lessons", "You have #{some(count, 'lesson')} still to come.", "Schedule. Teach or cancel each one first.") if count.positive?
    end

    def weekly
      count = RecurringSeries.where(coach_profile: @coach, status: "active").count
      return unless count.positive?

      Item.new("weekly", "#{some(count, 'weekly lesson')} #{count == 1 ? 'is' : 'are'} still running.", "Schedule. End each weekly lesson first.")
    end

    # An open class is on offer whether or not anyone has joined, so it is ended by the coach, not
    # by closing.
    def classes
      return unless GroupClass.where(coach_profile: @coach, status: "open").where("ends_at > ?", @now).exists? ||
                    GroupClassSeries.where(coach_profile: @coach, status: "active").exists?

      Item.new("classes", "You have a group class still to come, or a weekly class still running.", "Schedule. Cancel each one first.")
    end

    # Ended, or cancelled late, and not charged yet (CardChargesJob, ClassPaymentsJob). Where payments
    # are off nothing is ever charged, so nothing waits.
    def settling
      return unless Payments.on?

      return unless Lesson.where(coach_profile: @coach, status: "confirmed", ends_at: ..@now).exists? ||
                    Payments::Charge.cancellations_owed.where(coach_profile: @coach).includes(:cancellation).any? { _1.cancellation.charged? } ||
                    GroupClass.where(coach_profile: @coach, status: "open", settled_at: nil, ends_at: ..@now).exists?

      Item.new("settling", "A lesson or class that ended, or was cancelled late, is still being charged.",
               "Nothing to do. This takes a few minutes, or longer while a report about the lesson waits. Then try again.")
    end

    # Everything the Requests screen counts: bookings, weekly requests, lessons to move, weather and
    # no-show reports, lost holds, disagreements to answer, late class cancellations.
    def requests
      count = Requests.waiting_count(@coach)
      return unless count.positive?

      Item.new("requests", "#{some(count, 'request')} #{count == 1 ? 'is' : 'are'} waiting for your answer.", "Schedule, under Requests. Answer each one first.")
    end

    # What the coach sent that a student hasn't answered: lesson links, weekly lesson links, new times
    # proposed for a lesson, and package links.
    def sent
      links = Lesson.where(coach_profile: @coach, status: "waiting_for_student", recurring_series_id: nil).where("starts_at > ?", @now).count +
              RecurringSeries.where(coach_profile: @coach, status: "waiting_for_student").count
      moves = Requests.waiting_reschedules_all_sides(@coach).where(requested_by_id: @user.id).count
      packages = @coach.package_links.where(cancelled_at: nil).where.not(id: PackagePurchase.paid.select(:package_link_id))
                       .joins(:package).where.not(packages: { status: "deleted" }).count
      parts = [ ([ links, "lesson link" ] if links.positive?), ([ moves, "new time" ] if moves.positive?),
                ([ packages, "package link" ] if packages.positive?) ].compact
      return if parts.empty?

      count = links + moves + packages
      Item.new("sent", "#{parts.map { some(*_1) }.to_sentence} you sent #{count == 1 ? 'is' : 'are'} waiting for a student.",
               "Cancel each one, or wait for the student's answer.")
    end

    def deciding
      count = Disagreement.undecided.joins(:lesson).where(lessons: { coach_profile_id: @coach.id }).count
      Item.new("deciding", "HiCoach is still deciding about #{some(count, 'lesson')}.", "You can close once HiCoach has decided.") if count.positive?
    end

    def owed
      return unless available.negative?

      Item.new("owed", "Your wallet is #{Copy.money(-available)} below zero.", "Wallet. Write to HiCoach to settle what you owe.")
    end

    # The 48 hours a student has to contest a lesson are over before the coach leaves.
    def pending
      earnings = Wallet.pending_earnings(@coach, @now)
      return unless earnings.exists?

      Item.new("pending", "#{Copy.money(earnings.sum('coach_earnings.amount_cents'))} from your latest lessons is still pending.",
               "Wallet shows the day it becomes available. Close your account after that.")
    end

    # A payout HiCoach holds back, or one the bank turned away: neither can be sorted out with a
    # coach who can no longer sign in. One that is waiting for its Sunday, or on its way, is fine.
    def payout
      waiting = @coach.withdrawals.unpaid.to_a
      if (held = waiting.find(&:held?))
        Item.new("payout", "A payout of #{Copy.money(held.amount_cents)} is on hold while HiCoach checks it.", "You can close once HiCoach has released it.")
      elsif (failed = waiting.find { _1.status == "failed" })
        Item.new("payout", "A payout of #{Copy.money(failed.amount_cents)} couldn't be paid.",
                 "Settings, Bank account. Check the account, and close once the payout has been sent again.")
      end
    end

    def bank
      return unless available.positive? && Wallet.bank_account_needed?(@coach)

      Item.new("bank", "Your wallet has #{Copy.money(available)} and no bank account to pay it to.", "Settings, Bank account. Add one first.")
    end

    def some(count, word) = "#{count} #{word.pluralize(count)}"

    # --- Closing -----------------------------------------------------------------------------------

    # "A wallet above zero is paid on the next Sunday as usual": the withdrawal the coach would have
    # asked for. Inside the coach's lock, which Withdraw takes again (the same transaction).
    def pay_wallet
      Withdraw.new(@coach, now: @now).call if available.positive?
    end

    # docs/data-retention.md, "Closed accounts", point 1, the rows of it v2 has: the profile picture
    # and showcase video, device and calendar tokens, sign-in tokens and the password. The sign-in
    # tokens went with shut!, and each one's phone (push token) and iPhone calendar with it, by the
    # database's cascade. Chat photos and videos: v2 stores none. Removed from search and from other
    # people's lists: Identity::Access does that. Returns the files to delete from the bucket once
    # this is saved.
    def delete_at_once
      files = [ @coach.photo_key, @coach.video_key ].compact
      @coach.update_columns(photo_key: nil, video_key: nil, photo_url: nil, updated_at: @now)
      @user.update_columns(encrypted_password: nil)
      files
    end

    # What needs Google or the bucket, after the closing is saved and with no lock held. Each part is
    # tried on its own and a failure is reported: the account is closed all the same.
    def after_closing(files)
      # HiCoach gives up its access at Google and takes the lessons out of the calendar.
      attempt { GoogleCalendar::Disconnect.new(@user).call(now: @now) }
      # Whatever Google said, no calendar token is kept.
      attempt { @user.calendar_connections.destroy_all }
      files.each { |key| attempt { MediaStore.current&.delete(key) } }
      # Open chat connections are cut, and anything booked in this very second is closed free
      # (SwitchedOff::Close), now or by the sweep that runs every minute.
      SwitchedOff.follow(@user, now: @now)
    end

    def attempt
      yield
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { closed_account: "User #{@user.id}" })
    end

    def refuse(code, message) = raise(::Requests::Refused.new(code, message))
  end
end
