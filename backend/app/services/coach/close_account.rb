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
  # can't sign in. So closing asks for it (Coach::Withdraw), and sweep asks again for money that
  # reaches a closed coach's wallet later.
  #
  # The photo and video are files in the bucket, and the calendar connection is access HiCoach has
  # at Google. Each is forgotten here once it is gone there (delete_outside), right after closing and
  # again by sweep, so a file the bucket couldn't delete is not left behind with nothing pointing at
  # it. Nobody is shown a closed coach's photo or video meanwhile (CoachProfile#photo_link).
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

    # A student holds package credit with a coach who closed their account: it arrived after closing.
    # Reported every hour until staff remove the coach, which pays the student back.
    class CreditLeft < StandardError; end

    # Something only staff can settle for a coach who closed their account: the coach, the money it
    # is about, and why, in staff's words.
    ForStaff = Data.define(:coach, :cents, :line)

    def self.closed = CoachProfile.where(user_id: User.where.not(closed_at: nil).select(:id)).includes(:user)

    # Every hour (PackageCreditsJob), for each coach who closed their account: what closing couldn't
    # delete at Google or in the bucket is tried again, and money that has reached the wallet since
    # is asked to be paid. One coach's failure is reported and the next is still done.
    # shortcut: a few queries an hour for each closed coach, for good; when they are hundreds, pick
    # the coaches with a file, a calendar or an earning since their last withdrawal in one query.
    def self.sweep(now:)
      closed.find_each do |coach|
        closing = new(coach, now: now)
        closing.delete_outside
        closing.pay_later
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { closed_coach: "CoachProfile #{coach.id}" })
      end
    end

    # What sweep can't settle, for the admin Payouts page, which staff open every week: the closed
    # coaches whose students hold unused credit (credit), and those with money that can't be paid
    # out (unpaid). Each a list of ForStaff, by the coach's name. The same queries as sweep, and its
    # shortcut, for each time the page is opened.
    def self.for_staff(now:)
      closings = closed.sort_by { _1.user.name.downcase }.map { new(_1, now: now) }
      { credit: closings.filter_map(&:credit_left), unpaid: closings.flat_map(&:unpaid) }
    end

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @user = coach_profile.user
      @now = now.in_time_zone
    end

    # What closing deletes outside the database (docs/data-retention.md, "Closed accounts", point 1):
    # HiCoach's access to the coach's Google Calendar, and the photo and video in the bucket. A file's
    # key is kept until the bucket has deleted the file, so a failure can be tried again. The
    # calendar's tokens are not kept for another try: GoogleCalendar::Disconnect forgets them
    # whatever Google answers, as the policy's "at once" asks. Each part is tried on its own, and a
    # failure is reported with what it was about.
    def delete_outside
      attempt(calendar: "Google") { GoogleCalendar::Disconnect.new(@user).call(now: @now) }
      # Whatever Google said, no calendar token is kept.
      attempt(calendar: "tokens") { @user.calendar_connections.destroy_all }
      %i[photo_key video_key].each do |column|
        key = @coach[column] or next
        attempt(file: key) do
          store = MediaStore.current or raise MediaStore::Unavailable, "no bucket to delete from"
          store.delete(key)
          @coach.update_columns(column => nil, updated_at: @now)
        end
      end
    end

    # Money that reaches a closed coach's wallet later is paid as the rest was: a lesson a student
    # paid for late, a disputed payment the bank gave back, package credit that expired the day they
    # closed. A coach with nothing available is passed over. Money that can't be asked for (the
    # coach closed with an empty wallet and no bank account) raises Withdraw's refusal, so sweep
    # reports it, and staff read it on the Payouts page (unpaid).
    #
    # Not while a student holds package credit with them that arrived after closing (a package paid
    # for as the coach closed, whose answer from Airwallex came late; credit given back when HiCoach
    # decided a disagreement): the student can't use it, so staff remove the coach
    # (Admin::CoachRemovals), which pays the student back, some of it from this wallet. Until then
    # nothing is asked to be paid out, and staff are told every hour and on the Payouts page
    # (credit_left). A removed coach's students are paid back within minutes
    # (Packages::PayBack.sweep), and the wallet is paid after that.
    def pay_later
      if owed_back.any?
        raise CreditLeft, "A student holds package credit with a coach who closed their account. Remove the coach to pay it back." unless @coach.removed_at

        return
      end
      return unless available.positive?

      Withdraw.new(@coach, now: @now).call
    rescue ::Requests::Refused => e
      # Something took the money between the two lines above: nothing to pay.
      raise unless e.code == "nothing_to_withdraw"
    end

    # For staff: the unused credit students hold with this closed coach, which reached them after
    # closing. Removing the coach pays back what a package payment is behind (PayBack.preview); the
    # rest has no price and is settled by hand (PayBack.left_out). Nil when there is none, or the
    # coach is removed already and PayBack.sweep is paying it back.
    def credit_left
      return if @coach.removed_at

      back = owed_back
      by_hand = ::Packages::PayBack.left_out(@coach, now: @now)
      names = (back.map(&:payer) + by_hand.map { _1.first.payer }).map(&:name).uniq.sort
      return if names.empty?

      cents = back.sum(&:cents)
      line = "#{names.to_sentence} #{names.one? ? 'has' : 'have'} unused credit. " +
             [ ("Removing the coach pays back #{Copy.money(cents)}." if back.any?),
               ("#{back.any? ? 'Some of it' : 'It'} has no payment behind it, so nothing goes back for it: settle it by hand." if by_hand.any?) ].compact.join(" ")
      ForStaff.new(coach: @coach, cents: cents, line: line)
    end

    # For staff: this closed coach's money that can't be paid out, and why. A payout on hold, a
    # payout the bank turned away, and money in the wallet with no bank account to ask for it to
    # (not while students' credit holds the wallet: some of it is theirs).
    def unpaid
      waiting = @coach.withdrawals.unpaid.to_a
      held = waiting.select(&:held?).map { ForStaff.new(coach: @coach, cents: _1.amount_cents, line: "A payout is on hold. It is paid once it is released.") }
      failed = waiting.select { _1.status == "failed" && !_1.held? }.map do
        ForStaff.new(coach: @coach, cents: _1.amount_cents, line: "The bank turned the payout away, and the coach can't sign in to correct the bank account.")
      end
      no_bank = if owed_back.empty? && available.positive? && Wallet.bank_account_needed?(@coach)
        ForStaff.new(coach: @coach, cents: available, line: "This is in the wallet with no bank account to pay it to, and the coach can't sign in to add one.")
      end
      [ *held, *failed, no_bank ].compact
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

      # The coach's lock: a booking, a package bought or a charge that is going through is either seen
      # here as outstanding, or finds the account closed.
      CoachLock.with(@coach) do
        @user.lock!("FOR NO KEY UPDATE")
        Identity::Access.check!(@user)
        # As it is now: a photo changed while this request was on its way is the one to delete.
        @coach.reload
        @available = nil
        refuse("close_outstanding", "Something is still outstanding, so your account can't be closed yet.") if outstanding.any?

        pay_wallet
        Identity::Access.shut!(@user, :closed_at, now: @now)
        delete_at_once
      end
      after_closing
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

    # What removing the coach would pay back to students for their unused package credit.
    def owed_back = @owed_back ||= ::Packages::PayBack.preview(@coach, now: @now)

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
    # proposed for a lesson, and package links. Not a link a student made for themself on the booking
    # page (PackageLinks::Offered): the coach never sent it and can't cancel it, and nothing can be
    # bought through it once the account is closed.
    def sent
      links = Lesson.where(coach_profile: @coach, status: "waiting_for_student", recurring_series_id: nil).where("starts_at > ?", @now).count +
              RecurringSeries.where(coach_profile: @coach, status: "waiting_for_student").count
      moves = Requests.waiting_reschedules_all_sides(@coach).where(requested_by_id: @user.id).count
      packages = @coach.package_links.where(cancelled_at: nil, from_booking_page: false).where.not(id: PackagePurchase.paid.select(:package_link_id))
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

    # The 48 hours a student has to disagree with a lesson are over before the coach leaves: nobody
    # could answer a disagreement written after. That goes for a lesson or class that earned the
    # coach nothing too (booked with credit HiCoach gave, or with a code for the whole price), which
    # the wallet doesn't show as pending.
    def pending
      earnings = Wallet.pending_earnings(@coach, @now)
      free_at = contest_over_at
      return unless earnings.exists? || free_at

      line = if earnings.exists?
        "#{Copy.money(earnings.sum('coach_earnings.amount_cents'))} from your latest lessons is still pending."
      else
        "A lesson or class of yours ended less than #{Wallet::CONTEST_HOURS} hours ago."
      end
      where = if free_at
        "A student has #{Wallet::CONTEST_HOURS} hours after a lesson to disagree with it. You can close your account after #{Copy.day_time(free_at)}."
      else
        "Wallet shows the day it becomes available. Close your account after that."
      end
      Item.new("pending", line, where)
    end

    # When the last contest window still open closes (Disagreements.until), or nil when none is open:
    # a lesson or class that ended less than 48 hours ago, and a cancelled lesson the student can
    # still disagree with, whose 48 hours run from the time it was booked for.
    def contest_over_at
      since = @now - Wallet::CONTEST_HOURS.hours
      lessons = Lesson.where(coach_profile: @coach).where("ends_at > ?", since)
      ended = lessons.where(status: %w[confirmed completed], ends_at: ..@now).maximum(:ends_at)
      cancelled = lessons.where(status: "cancelled").includes(:cancellation, :disagreement)
                         .select { Disagreements.open?(_1, side: "student", now: @now) }.map(&:ends_at).max
      classes = GroupClass.where(coach_profile: @coach, status: "open", ends_at: ..@now).where("ends_at > ?", since).maximum(:ends_at)
      [ ended, cancelled, classes ].compact.max&.+(Wallet::CONTEST_HOURS.hours)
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
    # people's lists: Identity::Access does that. The files in the bucket and the Google Calendar
    # connection go once this is saved (delete_outside); a photo from elsewhere (photo_url, from the
    # v1 import) is only a link, forgotten here.
    def delete_at_once
      @coach.update_columns(photo_url: nil, updated_at: @now)
      @user.update_columns(encrypted_password: nil)
    end

    # What needs Google or the bucket, after the closing is saved and with no lock held: the account
    # is closed whatever happens here, and sweep tries again what failed.
    def after_closing
      delete_outside
      # Open chat connections are cut, and anything booked in this very second is closed free
      # (SwitchedOff::Close), now or by the sweep that runs every minute.
      SwitchedOff.follow(@user, now: @now)
    end

    def attempt(**about)
      yield
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { closed_account: "User #{@user.id}", **about })
    end

    def refuse(code, message) = raise(::Requests::Refused.new(code, message))
  end
end
