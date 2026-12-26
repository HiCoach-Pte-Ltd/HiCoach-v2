module Coach
  # The coach's wallet (spec, "Payouts and earnings" and "Decisions from the plan review, 7 Dec 2026",
  # Money): what the coach has earned after HiCoach's fee and not yet withdrawn, in two amounts.
  #
  # - Pending: money from a lesson (a lesson charge, a charged cancellation, a package credit used)
  #   until 48 hours after that lesson's end time, the contest window; and, while the student or the
  #   coach disagrees about the lesson, until HiCoach decides (Disagreement; Joshua, 11 Dec 2026).
  #   A student's payment for a group class is pending for 48 hours from the class's end, and so is
  #   that class's share of a month paid monthly.
  # - Available: everything else, less what has been withdrawn. Upfront package money has no lesson
  #   and is available at once. A withdrawal takes all of it.
  # - A chargeback (spec, "Chargebacks") is an earning below zero that counts at once, and so does
  #   the amount coming back. Available can then be below zero: nothing can be withdrawn, and the
  #   next earnings make it up. A disputed package takes what its unused credit was worth, when it
  #   was "Paid upfront" (Packages::Chargeback).
  # - Money HiCoach gave back to the student after a disagreement is an earning below zero too, and
  #   counts from the same time as the lesson's own pay.
  # - So is HiCoach's part for its promo code, when a renewed package's credit pays the lesson after all.
  # - So is what the unused credit of a "Paid upfront" package was worth when HiCoach removed the
  #   coach (Packages::PayBack): it counts at once.
  #
  # - A withdrawal that was sent twice and arrived twice takes both amounts (Withdrawal#extra_cents; M212). The next
  #   earnings make it up, as for a chargeback.
  #
  # A withdrawal asked for by Saturday 11:59 pm Singapore time is paid that Sunday.
  #
  # A coach's first payout waits until staff have checked their ID (Payouts::IdFirst). Until then no Sunday is named.
  #
  # A coach needs a bank account to withdraw (spec, 9 Dec 2026). Where HiCoach has no Airwallex keys
  # nothing can be paid out, so no bank account is asked for and the tab says no money is sent.
  class Wallet
    CONTEST_HOURS = 48
    SATURDAY = 6 # Date#cwday, Monday = 1
    EARNINGS_SHOWN = 30
    WITHDRAWALS_SHOWN = 20
    MAX_PAGE = 1000
    # Shown where payments are off (no Airwallex keys): a withdrawal is recorded and nothing is paid.
    NOTICE = "Bank accounts come in a later update: on this test site no money is sent.".freeze
    # On the page of a lesson paid with credit moved from the old app too (LessonDetails).
    MOVED_CREDIT = "Credit from the old app adds nothing to your wallet.".freeze
    PAID_THERE = "A lesson paid for in the old app adds nothing to your wallet.".freeze
    MOVED_CREDIT_SAID_FOR = 30.days
    ID_FIRST = "once HiCoach has checked your ID".freeze
    BANK_NEEDED = "Add your bank account to withdraw.".freeze
    BANK_CHECK = "couldn't be paid: check your bank account".freeze
    BANK_FAILED = "#{BANK_CHECK.upcase_first}, and HiCoach will send it again".freeze

    # True when the coach must add a bank account before withdrawing.
    def self.bank_account_needed?(coach)
      Payments.on? && !coach.bank_accounts.current.exists?
    end

    # The Sunday a withdrawal made now is paid: a later one while the bank account waits (CoachBankAccount.pays_from).
    def self.paid_on(coach, now) = [ withdraw_on(now) + 1, coach.bank_accounts.current.first&.pays_from ].compact.max

    # When the lesson or the group class an earning is for ended; null for upfront package money.
    ENDED_AT = "COALESCE(lessons.ends_at, group_classes.ends_at)".freeze
    # An earning whose lesson, or place in a class, is disagreed about and not decided.
    DISAGREED = "EXISTS (SELECT 1 FROM disagreements d WHERE d.decided_at IS NULL AND " \
                "(d.lesson_id = lessons.id OR d.group_class_place_id = group_class_places.id))".freeze

    def self.available_earnings(coach, now)
      coach.coach_earnings.left_joins(:lesson, group_class_place: :group_class)
           .where("#{ENDED_AT} IS NULL OR coach_earnings.card_dispute_id IS NOT NULL OR (#{ENDED_AT} <= ? AND NOT #{DISAGREED})",
                  now - CONTEST_HOURS.hours)
    end

    def self.pending_earnings(coach, now)
      coach.coach_earnings.left_joins(:lesson, group_class_place: :group_class).where(card_dispute_id: nil)
           .where("#{ENDED_AT} > ? OR #{DISAGREED}", now - CONTEST_HOURS.hours)
    end

    # Below zero after a chargeback the wallet couldn't cover; then nothing can be withdrawn.
    def self.available_cents(coach, now)
      available_earnings(coach, now).sum("coach_earnings.amount_cents") - coach.withdrawals.sum("amount_cents + extra_cents")
    end

    # The Saturday whose midnight a withdrawal made now must beat: today on a Saturday.
    def self.withdraw_on(now)
      today = now.in_time_zone.to_date
      today + ((SATURDAY - today.cwday) % 7)
    end

    # What took money off the wallet, in the words that follow "for". entries: the CoachEarnings to look at. A decision
    # that sends nothing to a card (the student never paid, and HiCoach had paid the coach) gives nobody a payment back.
    # twice: whether a withdrawal that arrived twice did.
    def self.taken_for(entries, twice: false)
      off = entries.where(amount_cents: ...0)
      decided = off.where(source: "refund").where.not(lesson_id: nil).where.not(lesson_id: CardPayment.joins(:card_refunds).where.not(lesson_id: nil).select(:lesson_id))
      classes = off.where(source: "refund", group_class_place_id: UnpaidCharge.where(paid_to: UnpaidCharge::NOBODY).select(:group_class_place_id))
      promo = off.where(source: "promo_code_returned")
      words = [ ("HiCoach's decision on a lesson" if decided.exists?), ("HiCoach's decision on a class" if classes.exists?),
                ("HiCoach's part of a promo code" if promo.exists?), ("a withdrawal that was paid twice" if twice) ].compact
      words.unshift("a payment a student gets back") if words.empty? || off.where.not(id: decided).where.not(id: classes).where.not(id: promo).exists?
      words.to_sentence
    end

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
    end

    # every_withdrawal: for staff, all of them instead of the last WITHDRAWALS_SHOWN.
    def call(every_withdrawal: false)
      available = self.class.available_cents(@coach, @now)
      pending = self.class.pending_earnings(@coach, @now).includes(lesson: :disagreement, group_class_place: %i[group_class disagreement]).to_a
      disagreed, dated = pending.partition { disagreed?(_1) }
      first = every_withdrawal ? { withdrawals: listed_withdrawals.map { withdrawal_row(_1) } } : withdrawals_page(1)
      {
        available_cents: available,
        pending_cents: pending.sum(&:amount_cents),
        pending: pending_lines(dated),
        disagreed_line: disagreed_line(disagreed),
        unpaid_line: unpaid_line,
        withdraw: withdraw(available),
        on_the_way: on_the_way,
        owed_line: owed_line(available),
        moved_credit_line: moved_credit_line,
        notice: Payments.on? ? id_notice : NOTICE,
        id_check: (IdPictures.new(@coach, now: @now).row if id_first?),
        bank_account: bank_account,
        withdrawals: first[:withdrawals],
        withdrawals_next_page: first[:next_page],
        earnings: earnings
      }
    end

    # The withdrawals, newest first, WITHDRAWALS_SHOWN a page. page: from 1; anything else is the first.
    def withdrawals_page(page)
      page = page.to_s.to_i.clamp(1, MAX_PAGE)
      rows = listed_withdrawals.offset((page - 1) * WITHDRAWALS_SHOWN).limit(WITHDRAWALS_SHOWN + 1).to_a
      { withdrawals: rows.first(WITHDRAWALS_SHOWN).map { withdrawal_row(_1) }, next_page: (page + 1 if rows.size > WITHDRAWALS_SHOWN) }
    end

    # Where a withdrawal stands, for the coach.
    def standing(withdrawal)
      case withdrawal.status
      when "paid" then "Paid on #{Copy.past_day(withdrawal.paid_on, @now)}"
      when "sending" then "On its way to your #{sent_to(withdrawal)}"
      when "used_up"
        "Couldn't be paid. It isn't sent again: the #{Copy.money(withdrawal.reduced_cents)} covers #{withdrawal.reduced_for}"
      when "failed"
        return BANK_FAILED unless new_account?(withdrawal)
        return "Couldn't be paid. It is on hold while HiCoach checks it" if withdrawal.held?
        return "Couldn't be paid. HiCoach will send it again, to your new bank account, #{ID_FIRST}" if id_first?

        "Couldn't be paid. HiCoach will send it again, to your new bank account#{", on #{Copy.day(account.pays_from)}" if account.waits?(@now)}"
      else
        if withdrawal.held? then "On hold while HiCoach checks it"
        elsif id_first? then "Waits until HiCoach has checked your ID"
        elsif to_be_paid?(withdrawal) then "To be paid on #{Copy.day(withdrawal.pay_on(account))}"
        else "Waiting for HiCoach's approval"
        end
      end
    end

    private

    # What of the old app isn't here: for 30 days after the move, what they earned there; and a lesson they taught
    # lately on its credit, as only package credit pays the coach (Credits::Settle), or that was paid for there.
    def moved_credit_line
      moved_on = @coach.moved_on
      lines = [ (MoneyPage::OLD_APP_LINE if moved_on && @now.to_date < moved_on + MOVED_CREDIT_SAID_FOR), (MOVED_CREDIT if taught_on_moved_credit?), (PAID_THERE if taught_paid_there?) ]
      lines.compact.join(" ").presence
    end

    def taught_on_moved_credit?
      CreditUse.where(status: "used").joins(:credit_batch, :lesson)
               .exists?(credit_batches: { source: "moved" },
                        lessons: { coach_profile_id: @coach.id, ends_at: (@now - MOVED_CREDIT_SAID_FOR)..@now })
    end

    def taught_paid_there?
      Lesson.paid_there_taught_here.exists?(coach_profile_id: @coach.id, status: "completed", reserved_credit_minutes: 0, ends_at: (@now - MOVED_CREDIT_SAID_FOR)..@now)
    end

    # Pending until HiCoach decides, so with no day to name.
    def disagreed?(earning)
      disagreement = earning.subject&.disagreement
      earning.card_dispute_id.nil? && !disagreement.nil? && !disagreement.decided?
    end

    # "S$76.12 waits until HiCoach decides about a lesson."; nil when nothing does.
    def disagreed_line(earnings)
      return if earnings.empty?

      lessons, places = %i[lesson_id group_class_place_id].map { |id| earnings.filter_map(&id).uniq.size }
      "#{Copy.money(earnings.sum(&:amount_cents))} waits until HiCoach decides about #{lessons_and_places(lessons, places)}."
    end

    # "a lesson", "2 lessons and a place in a class"
    def lessons_and_places(lessons, places)
      what = []
      what << (lessons == 1 ? "a lesson" : "#{lessons} lessons") if lessons.positive?
      what << (places == 1 ? "a place in a class" : "#{places} places in classes") if places.positive?
      what.to_sentence
    end

    # What students still owe for lessons and classes that are over, which isn't in the wallet until it is paid:
    # "S$80 for a lesson isn't paid yet. Your share is added once the student pays."; nil when nothing is owed. What
    # HiCoach has paid the coach meanwhile is in the wallet already.
    def unpaid_line
      owed = UnpaidCharge.owing.where(covered_at: nil).left_joins(:lesson, group_class_place: :group_class)
                         .where("lessons.coach_profile_id = :id OR group_classes.coach_profile_id = :id", id: @coach.id)
                         .pluck(:amount_cents, :payer_id, :lesson_id)
      return if owed.empty?

      lessons, places = owed.partition(&:last).map(&:size)
      who = owed.uniq { |_, payer, _| payer }.one? ? "the student pays" : "the students pay"
      "#{Copy.money(owed.sum(&:first))} for #{lessons_and_places(lessons, places)} isn't paid yet. Your share is added once #{who}."
    end

    def available_at(earning) = (earning.occasion.ends_at + CONTEST_HOURS.hours).in_time_zone

    # The day it becomes available; on that day the time, as it is still pending until then: "Mon 14 Dec",
    # "10:00 am today".
    def available_words(at) = at.to_date == @now.to_date ? "#{Copy.time(at)} today" : Copy.day(at)

    # One line for each day pending money becomes available, and today for each time: "S$160 available from Mon 14 Dec",
    # "S$80 available from 10:00 am today".
    def pending_lines(pending)
      pending.sort_by { available_at(_1) }.group_by { available_words(available_at(_1)) }.filter_map do |words, earnings|
        cents = earnings.sum(&:amount_cents)
        # What a package paid for a lesson, given back whole.
        next if cents.zero?

        at = available_at(earnings.first)
        # Below zero when a lesson's payment went back whole: the coach bears the fee.
        line = if cents.negative? then "#{Copy.money(-cents)} comes off #{at.to_date == @now.to_date ? 'at' : 'on'} #{words}"
        else "#{Copy.money(cents)} available from #{words}"
        end
        { amount_cents: cents, available_on: at.to_date.iso8601, line: line }
      end
    end

    # What a withdrawal made now would take, and when it would be paid.
    def withdraw(available)
      on = self.class.paid_on(@coach, @now) - 1
      by = Time.zone.local(on.year, on.month, on.day, 23, 59)
      paid = id_first? ? "on a Sunday, #{ID_FIRST}" : "on #{Copy.day(on + 1)}"
      # paid_line: what the question before withdrawing says. An app from before it says the day in paid_on, and then the notice.
      { amount_cents: [ available, 0 ].max, withdraw_by: by.iso8601, paid_on: (on + 1).iso8601, paid_line: "To be paid #{paid}.",
        line: id_first? ? "You can withdraw now. It is paid #{paid}." : "Withdraw by #{Copy.day_time(by)} to be paid #{paid}." }
    end

    # Read once: every line about when something is paid asks for it.
    def id_first?
      return @id_first if defined?(@id_first)

      @id_first = Payouts::IdFirst.waits?(@coach)
    end

    # On the Wallet tab, and in the question before withdrawing.
    def id_notice
      return unless id_first?

      "Your first payout waits until HiCoach has checked your ID. Until then no payout goes out, on any Sunday."
    end

    # Where payouts go: nil where payments are off; else the coach's bank account ("Withdrawals
    # go to your DBS / POSB account ending 4321.") or, with needed true, a line asking for one.
    def bank_account
      return nil unless Payments.on?

      return { needed: true, line: BANK_NEEDED } unless account

      { needed: false, line: "Withdrawals go to your #{account.line}.#{" #{changed_line}" if account.waits?(@now)}" }
    end

    # Read once: every line about when it is paid asks for it.
    def account
      return @account if defined?(@account)

      @account = @coach.bank_accounts.current.first
    end

    def changed_line
      "Your bank account was changed on #{Copy.day(account.changed_on)}. The first withdrawal there can be paid on #{Copy.day(account.pays_from)}#{", #{ID_FIRST}" if id_first?}. " \
        "Wasn't you? Write to #{Emails::HELP}."
    end

    # What a chargeback or a refund left the coach owing, when the wallet is below zero; else nil.
    def owed_line(available)
      return nil unless available.negative?

      what = self.class.taken_for(@coach.coach_earnings.where(withdrawal_id: nil), twice: owes_for_twice?)
      "You owe #{Copy.money(-available)} for #{what}. It comes off your next earnings, and you can withdraw again once it's cleared."
    end

    # One that arrived twice, and no withdrawal since: the wallet can only be withdrawn from once it is made up.
    def owes_for_twice?
      since = @coach.withdrawals.maximum(:extra_at)
      since.present? && !@coach.withdrawals.exists?(requested_at: since..)
    end

    # Withdrawals asked for and not paid yet: one amount, and a sentence for each way they stand, so each names the
    # same day or reason as its own row; nil when there are none. What the bank turned away is said first, while the
    # coach has something to put right.
    public def on_the_way
      waiting = @coach.withdrawals.unpaid.includes(:payouts).to_a
      return nil if waiting.empty?

      lines = waiting.group_by { stands(_1) }.sort.map do |(_, _, words), withdrawals|
        "#{Copy.money(withdrawals.sum(&:amount_cents))} #{words}."
      end
      { amount_cents: waiting.sum(&:amount_cents), paid_on: waiting.map { _1.pay_on(account) }.max.iso8601, line: lines.join(" ") }
    end

    # What the bank turned away while the coach has the account to put right, for Home: "S$228.36 couldn't be paid:
    # check your bank account." nil when there is none.
    public def failed_line
      failed = @coach.withdrawals.unpaid.where(status: "failed").reject { new_account?(_1) }
      "#{Copy.money(failed.sum(&:amount_cents))} #{BANK_CHECK}." if failed.any?
    end

    # For Home, which then names no Sunday: nil once the first payout doesn't wait for the ID, or with nothing to be paid.
    public def id_line
      return unless id_first? && (self.class.available_cents(@coach, @now).positive? || @coach.withdrawals.to_send.exists?)

      # Home's line opens Wallet, where the row is.
      pictures = IdPictures.new(@coach, now: @now)
      return "Your first payout waits until HiCoach has checked your ID." if pictures.state == "waiting"
      return "HiCoach needs new pictures of your ID. Your first payout waits until it has checked them." if pictures.asked_again

      "Send a picture of your ID. Your first payout waits until HiCoach has checked it."
    end

    # [order, its Sunday, words] for one that isn't paid yet.
    def stands(withdrawal)
      if withdrawal.status == "failed" && !new_account?(withdrawal) then [ 0, "", BANK_CHECK ]
      elsif withdrawal.status == "sending" then [ 1, "", "is on its way to your #{sent_to(withdrawal)}" ]
      elsif withdrawal.held? then [ 4, "", "is on hold while HiCoach checks it" ]
      elsif id_first? then [ 3, "", "waits until HiCoach has checked your ID" ]
      elsif to_be_paid?(withdrawal)
        [ 2, withdrawal.pay_on(account).iso8601, "is to be paid on #{Copy.day(withdrawal.pay_on(account))}" ]
      elsif withdrawal.status == "requested" then [ 3, "", "is waiting for HiCoach's approval" ]
      else [ 3, "", "is waiting to be paid" ]
      end
    end

    # Whether its Sunday is still to come. One that failed has none of its own: it can be sent again on any day, but not
    # before the first Sunday of an account that was changed.
    def to_be_paid?(withdrawal)
      withdrawal.status == "failed" ? account&.waits?(@now) : withdrawal.status == "requested" && withdrawal.pay_on(account) >= @now.to_date
    end

    # The account is named once the coach has another one now, whose line stands beside it: this money still goes to the old one.
    # Not always the latest payout: an earlier one that seemed to have failed can be the one that was made (Payouts::Outcome).
    def sent_to(withdrawal)
      payout = withdrawal.payouts.reject(&:failed?).max_by(&:created_at)
      payout && account && payout.recipient_id != account.recipient_id ? payout.bank_line : "bank"
    end

    # Whether the coach's bank account is another than the one a failed withdrawal was sent to.
    def new_account?(withdrawal)
      last = withdrawal.latest_payout
      !account.nil? && !last.nil? && account.recipient_id != last.recipient_id
    end

    # One that failed and that a payment which went back then used up is among them, with nothing left (S$0) and what took it.
    def listed_withdrawals = @coach.withdrawals.order(requested_at: :desc, id: :desc)

    def withdrawal_row(withdrawal)
      { id: withdrawal.id, amount_cents: withdrawal.amount_cents, status: withdrawal.status,
        requested_at: withdrawal.requested_at.in_time_zone.iso8601,
        paid_on: (withdrawal.to_send? ? withdrawal.pay_on(account) : withdrawal.paid_on).iso8601,
        line: "#{standing(withdrawal)}#{reduced(withdrawal) unless withdrawal.used_up?}#{twice(withdrawal)}" }
    end

    # ", less S$80 for a payment a student gets back" for a withdrawal a chargeback or a refund came off.
    def reduced(withdrawal)
      ", less #{Copy.money(withdrawal.reduced_cents)} for #{withdrawal.reduced_for}" if withdrawal.reduced_cents.positive?
    end

    # ", and S$1,319.56 was paid a second time" for one that arrived twice.
    def twice(withdrawal)
      ", and #{Copy.money(withdrawal.extra_cents)} was paid a second time" if withdrawal.extra_cents.positive?
    end

    # The latest earnings, newest first; available_on is set while one is still pending. waiting_line is what a row
    # says in place of that day: on the day itself the time, and for one that waits for HiCoach's decision that.
    def earnings
      limit = @now - CONTEST_HOURS.hours
      @coach.coach_earnings.includes(lesson: %i[learner disagreement cancellation promo_code], package_purchase: %i[payer credit_batch],
                                     group_class_place: [ :learner, :disagreement, { group_class: :sport } ])
            .order(earned_at: :desc, id: :desc).limit(EARNINGS_SHOWN * 2).group_by { one_row(_1) }.values.first(EARNINGS_SHOWN).map do |parts|
        earning = parts.first
        waits = disagreed?(earning)
        pending = !waits && earning.occasion && earning.card_dispute_id.nil? && earning.occasion.ends_at > limit
        at = available_at(earning) if pending
        { id: earning.id, amount_cents: parts.sum(&:amount_cents), title: title(earning),
          earned_at: earning.earned_at.in_time_zone.iso8601, dated_on: dated_on(earning).iso8601,
          available_on: at&.to_date&.iso8601,
          waiting_line: if waits then "waits for HiCoach's decision"
                        elsif at&.to_date == @now.to_date then "available from #{available_words(at)}"
                        end }
      end
    end

    # A lesson paid with the credit of two packages is two entries, but one row. Twice the rows are read, so the last
    # row shown has all of its parts.
    def one_row(earning)
      earning.source == "package_credit_used" && earning.lesson_id ? [ earning.lesson_id, title(earning) ] : earning.id
    end

    # The day a row shows. Money taken when a lesson or class ends shows that lesson's day (Singapore), not the
    # charge's, which can be after midnight (issue #254). A cancellation charge shows the day of the cancelling, and credit
    # that ended unused its last day (M173). Everything else (a chargeback, a refund) shows the day it happened.
    def dated_on(earning)
      at = earning.at_end? && earning.occasion ? earning.occasion.starts_at : earning.happened_at
      at.in_time_zone.to_date
    end

    # "Package paid upfront, Lisa Tan" when the purchase is known.
    def buyer(earning, text)
      name = earning.package_purchase&.payer&.name
      name ? "#{text}, #{name}" : text
    end

    # Why a cancelled lesson still paid (issue #257): the student cancelled late and was charged, or
    # weather cancelled it, which is charged and gives the student credit for another lesson.
    def cancelled(earning)
      cancellation = earning.lesson&.cancellation
      if cancellation&.late? then "Late cancellation charge"
      elsif cancellation&.reason == "weather" then "Weather cancellation"
      else "Cancelled lesson"
      end
    end

    public def title(earning)
      name = earning.learner&.name
      # A package's payment the bank took back, for its unused credit (Packages::Chargeback).
      if earning.card_dispute_id && earning.package_purchase_id
        paid = earning.package_purchase.package? ? "package payment" : "payment"
        return buyer(earning, earning.source == "chargeback" ? "Disputed #{paid}" : "Disputed #{paid} returned")
      end

      case earning.source
      when "lesson_charge" then name ? "Lesson with #{name}" : "Lesson"
      when "cancellation_charge" then [ cancelled(earning), name ].compact.join(", ")
      when "class_charge", "class_month" then "#{earning.occasion&.shown_title || 'Group class'}#{", #{name}" if name}"
      when "package_credit_used"
        from = earning.package_purchase&.package? == false ? "from credit" : "from a package"
        name ? "Lesson with #{name}, #{from}" : "Lesson #{from}"
      when "chargeback"
        dispute = earning.card_dispute
        # With money that came back for the same dispute in the list, nothing says which row it was for.
        kept_off = dispute&.stays_off_though_won? && dispute.coach_earnings.none? { _1.source == "chargeback_returned" }
        said = kept_off ? "Dispute won, already refunded" : "Disputed payment"
        name ? "#{said}, #{name}" : said
      when "chargeback_returned" then name ? "Disputed payment returned, #{name}" : "Disputed payment returned"
      # It comes off with the decision, before the refund is sent, and also when that fails.
      when "refund" then name ? "HiCoach's decision, #{name}" : buyer(earning, "HiCoach's decision")
      when "refund_made_up" then name ? "Paid by HiCoach, too much was given back, #{name}" : "Paid by HiCoach, too much was given back"
      when "promo_code" then [ "HiCoach paid for #{earning.promo_code&.code || 'a promo code'}", name ].compact.join(", ")
      when "promo_code_returned" then [ "Taken back for #{earning.lesson&.promo_code&.code || 'a promo code'}, credit paid the lesson", name ].compact.join(", ")
      when "package_credit_expired" then buyer(earning, "#{earning.package_purchase&.package? == false ? 'Credit' : 'Package credit'} that expired unused")
      when "package_paid_back" then buyer(earning, "Unused package credit paid back")
      else buyer(earning, "Package paid upfront")
      end
    end
  end
end
