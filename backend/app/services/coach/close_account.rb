module Coach
  # The coach's side of a person closing their own account (spec, "A coach who leaves", built 22 Dec
  # 2026). Identity::CloseAccount decides the closing, for the whole login; this says what is
  # outstanding for a coach, what closing does to a coach's things, and what happens after.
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
  # The photo and video are files in the bucket. Each is forgotten here once it is gone there
  # (delete_outside), right after closing and again by the hourly sweep, so a file the bucket couldn't
  # delete is not left behind with nothing pointing at it. Nobody is shown a closed coach's photo or
  # video meanwhile (CoachProfile#photo_link).
  class CloseAccount
    Item = Identity::CloseAccount::Item
    # Before where each thing is dealt with, for a login that also has student screens.
    SCREENS = "Coach screens".freeze
    SCHEDULE = "/schedule".freeze
    BANK_ACCOUNT = "/settings/bank-account".freeze

    # A student holds package credit with a coach who closed their account: it arrived after closing.
    # Reported every hour until staff remove the coach, which pays the student back.
    class CreditLeft < StandardError; end

    # Something only staff can settle for a coach who closed their account: the coach, the money it
    # is about, and why, in staff's words.
    ForStaff = Data.define(:coach, :cents, :line)

    def self.closed = CoachProfile.where(user_id: Identity::Access.closed.select(:id)).includes(:user)

    # Every hour (Identity::CloseAccount.sweep), for each coach who closed their account: money that
    # has reached the wallet since is asked to be paid. One coach's failure is reported and the next
    # is still done.
    # shortcut: a few queries an hour for each closed coach, for good; when they are hundreds, pick
    # the coaches with an earning since their last withdrawal in one query.
    def self.sweep(now:)
      closed.find_each do |coach|
        new(coach, now: now).pay_later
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

    # What closing deletes outside the database for a coach (docs/data-retention.md, "Closed accounts",
    # point 1): the pictures of their ID, unless a first payout waits for them, and the photo and video in the bucket. A file's key is kept until the bucket has deleted
    # the file, so a failure can be tried again. Each file is tried on its own.
    def delete_outside
      IdPictures.leave(@coach, now: @now)
      %i[photo_key video_key].each do |column|
        key = @coach[column] or next
        Identity::CloseAccount.attempt(@user, file: key) do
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
    # rest has no price and is settled by hand (PayBack.left_out). Removing pays back credit that was given
    # up too, so the amount is the one the coach's page says (Admin::CoachRemovals.plan). Nil when nobody waits
    # for any, or the coach is removed already and PayBack.sweep is paying it back.
    def credit_left
      return if @coach.removed_at

      back = owed_back
      by_hand = ::Packages::PayBack.left_out(@coach, now: @now)
      names = (back.map(&:payer) + by_hand.map { _1.first.payer }).map(&:name).uniq.sort
      return if names.empty?

      cents = Admin::CoachRemovals.plan(@coach, now: @now).cents
      given_up = cents - back.sum(&:cents)
      of_those = "for credit that students gave up by closing their account"
      goes = "Removing the coach pays back #{Copy.money(cents)}#{back.any? ? (", #{Copy.money(given_up)} of it #{of_those}" if given_up.positive?) : " #{of_those}"}." if cents.positive?
      stays = "#{back.any? ? 'Some of it' : 'It'} has no payment behind it, so nothing goes back for it: settle it by hand." if by_hand.any?
      line = [ "#{names.to_sentence} #{names.one? ? 'has' : 'have'} unused credit.", *(back.any? ? [ goes, stays ] : [ stays, goes ]) ].compact.join(" ")
      ForStaff.new(coach: @coach, cents: cents, line: line)
    end

    # For staff: this closed coach's money that can't be paid out, and why. A payout on hold, a
    # payout the bank turned away, a first payout that waits for the ID, and money in the wallet with no bank account to ask for it to
    # (not while students' credit holds the wallet: some of it is theirs).
    def unpaid
      waiting = @coach.withdrawals.unpaid.to_a
      held = waiting.select(&:held?).map { ForStaff.new(coach: @coach, cents: _1.amount_cents, line: "A payout is on hold. It is paid once it is released.") }
      failed = waiting.select { _1.status == "failed" && !_1.held? }.map do
        ForStaff.new(coach: @coach, cents: _1.amount_cents, line: "The bank turned the payout away, and the coach can't sign in to correct the bank account.")
      end
      asked = waiting.select { _1.status == "requested" && !_1.held? }
      no_id = (asked.any? && Payouts::IdFirst.waits?(@coach) ? asked : []).map do
        ForStaff.new(coach: @coach, cents: _1.amount_cents, line: "The first payout waits until you have checked the coach's ID. #{IdPictures.waiting?(@coach) ? 'The pictures are on their page.' : "They can't sign in to send a picture, so write to them."}")
      end
      no_bank = if owed_back.empty? && available.positive? && Wallet.bank_account_needed?(@coach)
        ForStaff.new(coach: @coach, cents: available, line: "This is in the wallet with no bank account to pay it to, and the coach can't sign in to add one.")
      end
      [ *held, *failed, *no_id, no_bank ].compact
    end

    # What closing does to a coach's things, for the screen.
    def does
      [ "Your profile and booking page are hidden at once. Nobody can find you or book you.",
        "Your students can still read their chats with you. Nobody can send new messages.",
        wallet_line ].compact
    end

    # What of a coach's is deleted at once, for the screen's sentence about it.
    def deleted = [ "photo", "showcase video" ]

    # What else of a coach's is kept, for the screen.
    def kept = ("The bank account you were paid to, as its bank and last 4 digits, stays on your payout records." if @coach.bank_accounts.any?)

    # What closing does to a coach's records, inside the closing's lock (the coach's own).
    #
    # "A wallet above zero is paid on the next Sunday as usual": the withdrawal the coach would have
    # asked for (Withdraw takes the coach's lock again, in the same transaction). A photo from
    # elsewhere (photo_url, from the v1 import) is only a link, forgotten here; the files in the bucket
    # go once the closing is saved (delete_outside). Removed from search and from other people's
    # lists: Identity::Access does that.
    def settle
      Withdraw.new(@coach, now: @now).call if available.positive?
      @coach.update_columns(photo_url: nil, updated_at: @now)
      # The totals of the hours read from the coach's own calendar (Coach::DayHours), which otherwise
      # stay after closing, go now: the calendar connection is gone, so they hold nothing from it, and
      # nothing shows them to a closed coach (Joshua, Q60). The nightly sweep leaves
      # closed coaches out (Coach::DayHours.sweep), so they aren't saved back. The lesson records they
      # were drawn from stay under the money rows, as before.
      CoachDayHours.where(coach_profile: @coach).delete_all
    end

    # --- What is outstanding ---------------------------------------------------------------------
    #
    # Decided (Joshua, 7, 11 and 21 Dec 2026): credit, lessons and owed. weekly and classes are the
    # same words: a weekly lesson's weeks and a class with students are lessons to come. The rest is
    # Recommended: Claude's choice, 22 Dec 2026, each on the cautious side.
    def outstanding
      [ credit, lessons, weekly, classes, settling, requests, sent, deciding, owed, pending, payout, bank ].compact
    end

    private

    def available = @available ||= Wallet.available_cents(@coach, @now)

    # What removing the coach would pay back to students for their unused package credit.
    # Not credit given up by closing an account: it waits for nobody, and is the coach's on its last day.
    def owed_back = @owed_back ||= ::Packages::PayBack.preview(@coach, now: @now).reject { _1.batch.given_up_at && !@coach.removed_at }

    # What is in the wallet now, paid on the Sunday a withdrawal made now is (Coach::Wallet.paid_on), and
    # what was asked for before and isn't paid yet, in the wallet's words. nil while the only money is still
    # pending: that stops the closing, and is said there.
    def wallet_line
      wallet = Wallet.new(@coach, now: @now).call
      lines = [ (available_line if available.positive?), wallet[:on_the_way]&.fetch(:line) ].compact
      # Nobody can read the Wallet tab after closing.
      if lines.any? && Payouts::IdFirst.waits?(@coach)
        lines << if IdPictures.waiting?(@coach) then "HiCoach keeps the pictures of your ID until it has checked them, then deletes them."
        else "You can't send a picture of your ID after closing, so send it first, under Settings."
        end
      end
      return lines.join(" ") if lines.any?

      "Your wallet is empty, so nothing is paid out." if wallet[:pending_cents].zero?
    end

    # Coach::Withdraw refuses while a bank account is needed, so no day is said then.
    def available_line
      return "The #{Copy.money(available)} in your wallet can't be paid until you add a bank account." if Wallet.bank_account_needed?(@coach)

      account = @coach.bank_accounts.current.first
      to = " to your #{account.line}" if account && Payments.on?
      return "The #{Copy.money(available)} in your wallet is paid#{to} #{Wallet::ID_FIRST}." if Payouts::IdFirst.waits?(@coach)

      on = Wallet.paid_on(@coach, @now)
      "The #{Copy.money(available)} in your wallet is paid#{to} on #{Copy.day(on)}#{", as usual" if on == Wallet.withdraw_on(@now) + 1}."
    end

    def credit
      batches = CreditBatch.where(coach_profile: @coach).bookable(Credits.today(@now)).where("minutes > paid_back_minutes")
                           .includes(:payer, :credit_uses).select { _1.left_minutes.positive? }
      names = batches.map { _1.payer.name }.uniq.sort
      return if names.empty?

      shown = names.first(3) + (names.size > 3 ? [ "#{names.size - 3} more" ] : [])
      Item.new("credit", "#{some(names.size, 'student')} still #{names.one? ? 'has' : 'have'} unused credit with you: #{shown.to_sentence}.",
               [ "Students. To leave before the credit is used, write to #{Emails::HELP}.",
                 ("Pause your packages too (Settings, Packages), so nobody buys or renews one." if @coach.packages.any?(&:active?)) ].compact.join(" "),
               "/students")
    end

    def lessons
      count = Lesson.where(coach_profile: @coach, status: "confirmed").where("ends_at > ?", @now).count
      Item.new("lessons", "You have #{some(count, 'lesson')} still to come.", "Schedule. Teach or cancel each one first.", SCHEDULE) if count.positive?
    end

    def weekly
      count = RecurringSeries.where(coach_profile: @coach, status: "active").count
      return unless count.positive?

      Item.new("weekly", "#{some(count, 'weekly lesson')} #{count == 1 ? 'is' : 'are'} still running.", "Schedule. End each weekly lesson first.", SCHEDULE)
    end

    # An open class is on offer whether or not anyone has joined, so it is ended by the coach, not
    # by closing.
    def classes
      return unless GroupClass.where(coach_profile: @coach, status: "open").where("ends_at > ?", @now).exists? ||
                    GroupClassSeries.where(coach_profile: @coach, status: "active").exists?

      Item.new("classes", "You have a group class still to come, or a weekly class still running.", "Schedule. Cancel each one first.", SCHEDULE)
    end

    # Ended, or cancelled late, and not charged yet (CardChargesJob, ClassPaymentsJob). Where payments
    # are off nothing is ever charged, so nothing waits.
    def settling
      return unless Payments.on?

      return unless Lesson.where(coach_profile: @coach, status: "confirmed", ends_at: ..@now).exists? ||
                    Payments::Charge.still_to_charge(coach_profile: @coach, now: @now).any? ||
                    GroupClass.where(coach_profile: @coach, status: "open", settled_at: nil, ends_at: ..@now).exists? ||
                    charged_after_all.exists?

      Item.new("settling", "A lesson or class that ended, or was cancelled late, is still being charged.",
               "Nothing to do. This takes a few minutes, or longer while a report about it waits. Then try again.")
    end

    # Places HiCoach decided are charged after all. Not one whose payer closed their account since: no card of theirs is
    # charged again, so the coach would wait for ever. Staff have it on the Payouts page (Payouts::NeedsYou).
    def charged_after_all
      GroupClassPlace.to_charge_after_all.where(group_class_id: GroupClass.where(coach_profile: @coach).select(:id))
                     .where.not(payer_id: Identity::Access.closed.select(:id))
    end

    # Everything the Requests screen counts: bookings, weekly requests, lessons to move, weather and
    # no-show reports, lost holds, disagreements to answer, late class cancellations.
    def requests
      count = Requests.waiting_count(@coach)
      return unless count.positive?

      Item.new("requests", "#{some(count, 'request')} #{count == 1 ? 'is' : 'are'} waiting for your answer.", "Schedule, under Requests. Answer each one first.",
               "/schedule?show=requests")
    end

    # What the coach sent that a student hasn't answered: lesson links, weekly lesson links, new times
    # proposed for a lesson, and package links. Not a link a student made for themself on the booking
    # page (PackageLinks::Offered): the coach never sent it and can't cancel it, and nothing can be
    # bought through it once the account is closed.
    def sent
      links = Lesson.where(coach_profile: @coach, status: "waiting_for_student", recurring_series_id: nil).where("starts_at > ?", @now).count +
              RecurringSeries.where(coach_profile: @coach, status: "waiting_for_student").count
      moves = Requests.waiting_reschedules_all_sides(@coach).where(requested_by_id: @user.id).count
      packages = @coach.package_links.where(cancelled_at: nil, from_booking_page: false).where.not(id: PackagePurchase.linked)
                       .joins(:package).where.not(packages: { status: "deleted" }).count
      parts = [ ([ links, "lesson link" ] if links.positive?), ([ moves, "new time" ] if moves.positive?),
                ([ packages, "package link" ] if packages.positive?) ].compact
      return if parts.empty?

      count = links + moves + packages
      Item.new("sent", "#{parts.map { some(*_1) }.to_sentence} you sent #{count == 1 ? 'is' : 'are'} waiting for a student.",
               "Cancel each one, or wait for the student's answer.", sent_address(schedule: links + moves, packages: packages))
    end

    # Lesson links and new times are cancelled from Schedule, package links from Packages. With both, no
    # one screen finishes it.
    def sent_address(schedule:, packages:)
      return SCHEDULE if packages.zero?

      "/settings/packages" if schedule.zero?
    end

    def deciding
      open = Disagreement.undecided.of_coach(@coach)
      counts = { "lesson" => open.for_lessons.count, "class place" => open.for_classes.count }.select { _2.positive? }
      return if counts.empty?

      Item.new("deciding", "HiCoach is still deciding about #{counts.map { |what, count| some(count, what) }.to_sentence}.", "You can close once HiCoach has decided.")
    end

    def owed
      return unless available.negative?

      Item.new("owed", "Your wallet is #{Copy.money(-available)} below zero.", "Wallet. Write to #{Emails::HELP} to settle what you owe.", "/wallet")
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
      Item.new("pending", line, where, ("/wallet" unless free_at))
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
        Item.new("payout", "A withdrawal of #{Copy.money(held.amount_cents)} is on hold while HiCoach checks it.", "You can close once HiCoach has released it.")
      elsif (failed = waiting.find { _1.status == "failed" })
        Item.new("payout", "A withdrawal of #{Copy.money(failed.amount_cents)} couldn't be paid.",
                 "Settings, Bank account. Check the account, and close once the withdrawal has been sent again.", BANK_ACCOUNT)
      end
    end

    def bank
      return unless available.positive? && Wallet.bank_account_needed?(@coach)

      Item.new("bank", "Your wallet has #{Copy.money(available)} and no bank account to pay it to.", "Settings, Bank account. Add one first.",
               BANK_ACCOUNT)
    end

    def some(count, word) = "#{count} #{word.pluralize(count)}"
  end
end
