module Packages
  # A coach HiCoach removed pays back the package credit their students haven't used (spec, "A coach
  # who leaves" and "Package money"): the one time credit turns back into money.
  #
  # - What goes back: each unused credit's value, the package's price less HiCoach's fee divided by
  #   its hours (PackagePurchase#hour_cents), with the cents the rounding leaves, as Earn pays it to
  #   the coach. HiCoach's fee is not returned.
  # - "Paid per lesson": it is the money HiCoach still holds for that credit, so nothing comes off
  #   the wallet, and the coach is never paid for it. Only an hour the coach was paid for as expired
  #   before the lesson was on again (Earn.paid_as_expired) comes off the wallet.
  # - "Paid upfront": the coach has it already, so it comes off the wallet at once (an earning below
  #   zero, package_paid_back). A wallet with less goes below zero, as after a chargeback: withdrawals
  #   not yet sent are made smaller first (Payments::Chargeback.recover), HiCoach pays the rest, and
  #   the coach owes it.
  # - The money goes back to the card, or for PayNow the bank account, the package was paid with (a
  #   CardRefund on the purchase's payment; CardRefundsJob sends it and tries again while Airwallex can't
  #   be reached), and the credit can't be booked with any more (CreditBatch#paid_back_minutes). Airwallex
  #   sends PayNow money back for 90 days only: after that the refund fails, staff see it, and the payer reads that
  #   HiCoach is finding out how to send it ("too_late").
  # - The payer is told (package_paid_back), unless their own account is switched off: the money goes
  #   back all the same. They also get one email with all of their packages in it (PaidBackMailer).
  # - While their bank has the payment, or asks about it, the refund isn't sent (Payments::Chargeback.why_no_refund) and
  #   the payer reads that. They are told again when that changes (follow_up): it is sent, the bank paid them, or staff
  #   settled it by hand.
  #
  # Only credit that can still be booked with or that its payer gave up by closing their account, and credit past its last
  # day that a lesson booked in time held until switching the account off cancelled it (booked_in_time). Other credit past its last day is the
  # coach's, as always (Earn.expired). Credit a lesson that has started still holds stays with that
  # lesson. Credit with no package payment behind it (given back for weather, by the coach or by
  # HiCoach) has no price, so it is not paid back: staff read it on the coach's page (left_out).
  #
  # An hour of a package that came back for 4 weeks because the coach cancelled (Kept) is paid back too, off the wallet: the
  # coach was paid for it as expired, or upfront (M246). Also one that comes back only after the removal, when the
  # coach turned out not to have come to a lesson.
  #
  # Safe to run again, and by two at once: each batch is read again under the coach's lock, and what
  # is paid back is no longer left. LapseRequestsJob runs it every minute for removed coaches (sweep),
  # for credit that came back after the removal: a lesson that couldn't be cancelled at once.
  module PayBack
    # One batch of credit: the minutes unused and what goes back for them.
    # notice: what the payer was told once it is paid back; nil when nobody is told. waits: it isn't sent yet, because
    # of the payer's bank.
    # taken_cents: what the coach was paid for these hours already, as expired ("Paid per lesson", and Kept).
    Row = Data.define(:batch, :minutes, :cents, :taken_cents, :notice, :waits) do
      def initialize(taken_cents: 0, notice: nil, waits: false, **rest) = super(taken_cents: taken_cents, notice: notice, waits: waits, **rest)

      def purchase = Kept.purchase(batch)
      # PayNow money Airwallex won't send back any more (stands' "too_late").
      def too_late? = !waits && purchase.too_late_for_paynow_back?
      def payer = batch.payer
      # The part that comes off the coach's wallet.
      def wallet_cents = purchase.upfront? ? cents : taken_cents
    end

    # What removing the coach now would pay back, with nothing changed: for staff, before they
    # confirm. Credit held by lessons that removing cancels counts as unused.
    def self.preview(coach, now:)
      (open_batches(coach, now) + expired_batches(coach, now)).select { paid_for?(_1) && !bank_has?(_1) }.filter_map do |batch|
        minutes = unused_minutes(batch, now) + coming_back(batch, now)
        row_for(batch, minutes, now) if minutes.positive?
      end
    end

    # Unused credit that is not paid back, for staff: [[ batch, minutes ]].
    def self.left_out(coach, now:)
      open_batches(coach, now).reject { paid_for?(_1) || _1.given_up_at }.filter_map do |batch|
        minutes = batch.left_minutes + coming_back(batch, now)
        [ batch, minutes ] if minutes.positive?
      end
    end

    # Pays back what is unused now. Returns the rows paid back. It never raises: a batch that can't
    # be paid back is reported and left for the next sweep, and the others are still paid.
    def self.call(coach, now:)
      batches = open_batches(coach, now) + expired_batches(coach, now)
      ids = batches.select { paid_for?(_1) && unused_minutes(_1, now).positive? }.map(&:id)
      paid = ids.filter_map { one(coach, _1, now) }
      CardRefundsJob.perform_later if paid.any? { _1.cents.positive? }
      paid.filter_map(&:notice).group_by(&:user).each_value { email(_1) }
      paid
    end

    # shortcut: one query a minute for each removed coach, for good; when they are hundreds, mark
    # the coaches with nothing left to pay back and leave them out.
    def self.sweep(now:)
      CoachProfile.where.not(removed_at: nil).find_each do |coach|
        call(coach, now: now)
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { credit_not_paid_back: "CoachProfile #{coach.id}" })
      end
    end

    # Tells the payer once more when what they last read about this refund isn't so any more. Safe at any time; it never raises.
    def self.follow_up(refund)
      return unless refund.package_purchase&.paid?

      notice = refund.with_lock do
        payer = refund.paid.payer
        last = last_told(refund)
        now = stands(refund)
        next if last.nil? || now.nil? || Identity::Access.refused?(payer)

        before = last.data["stands"] || "going_back"
        # Staff also mark one as settled when the bank paid it all: nothing new for the payer.
        next if before == "bank_paid" && now[:stands] == "settled"
        # The bank can give part of it back, and later more.
        next if before == now[:stands] && (before != "to_settle" || last.data["bank_cents"] == now[:bank_cents])

        Notify.record(user: payer, kind: "package_paid_back", data: last.data.symbolize_keys.except(:stands, :bank_cents).merge(now, again: true))
      end
      email([ notice ]) if notice
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { paid_back_not_told: "CardRefund #{refund.id}" })
    end

    # Whether package_paid_back tells the payer why this refund isn't sent, so that refund_failed doesn't say it as well.
    def self.says_why?(refund) = refund.package_purchase&.paid? && last_told(refund).present? && stands(refund).present?

    # What `minutes` of a batch's unused credit are worth, in cents.
    def self.worth(batch, minutes)
      purchase = batch.package_purchase
      cents = if purchase.upfront?
        # The coach keeps the value of what lessons took; the rest, with the leftover cents, goes back.
        kept = batch.minutes - batch.paid_back_minutes - minutes
        purchase.coach_cents - purchase.hour_cents * kept / 60 - purchase.paid_back_cents
      else
        held = purchase.coach_cents - purchase.paid_out_cents - purchase.paid_back_cents
        last?(batch, minutes) ? held : [ purchase.hour_cents * minutes / 60, held ].min
      end
      [ cents, 0 ].max
    end

    # Whether these minutes are the last of a "Paid per lesson" package nobody has been paid for.
    def self.last?(batch, minutes)
      purchase = batch.package_purchase
      purchase.earned_minutes + batch.paid_back_minutes + minutes >= purchase.minutes
    end

    # Of a removed coach's batch past its last day: the minutes that lessons booked in time held until switching the account
    # off cancelled them, and that aren't paid back yet. Earn.expired leaves them for the student.
    def self.booked_in_time(batch) = batch.coach_profile.removed_at ? booked_minutes(batch) : 0
    def self.booked_minutes(batch) = booked_uses(batch).sum(&:minutes).clamp(0, batch.left_minutes)

    # Whether what a cancelled lesson held goes back to the payer as money, or went, though it is past its last day.
    def self.goes_back?(use)
      batch = use.credit_batch
      !use.paid_back_at.nil? || (!batch.coach_profile.removed_at.nil? && booked_uses(batch).include?(use))
    end

    # Since the account was switched off, which staff can have done some time before they removed the coach.
    def self.booked_uses(batch)
      off_at = batch.coach_profile.user.switched_off_at
      return [] unless off_at && paid_for?(batch)

      batch.credit_uses.select do |use|
        ended = use.lesson.cancellation if use.returned? && use.paid_back_at.nil?
        ended&.reason == SwitchedOff::REASON && ended.cancelled_at >= off_at
      end
    end

    # The minutes to pay back now. None while the payer's bank has the package's money: it gave it to the payer.
    def self.unused_minutes(batch, now)
      return 0 if bank_has?(batch)

      expired?(batch, now) ? booked_minutes(batch) : batch.left_minutes
    end

    # Whether this unused hour, which came back for 4 weeks, goes to the payer as money, or went.
    def self.kept_as_money?(batch)
      batch.money_back_minutes.positive? || (!batch.coach_profile.removed_at.nil? && batch.left_minutes.positive? && paid_for?(batch))
    end

    def self.expired?(batch, now) = batch.expires_on < Credits.today(now)
    def self.bank_has?(batch) = !!Kept.purchase(batch)&.card_disputes&.any? { Chargeback.taking?(_1) }

    # What goes back for these minutes. The part the coach was paid for as expired is undone first: it comes off the
    # wallet, and the purchase counts as if it was never paid.
    def self.row_for(batch, minutes, now)
      if batch.kept_from
        cents = batch.kept_from.hour_cents * minutes / 60
        return Row.new(batch: batch, minutes: minutes, cents: cents, taken_cents: cents)
      end

      taken = take_back(batch.package_purchase, minutes, batch.left_minutes - unused_minutes(batch, now)) if expired?(batch, now)
      Row.new(batch: batch, minutes: minutes, cents: worth(batch, minutes), taken_cents: taken.to_i)
    end

    # others: the batch's minutes that expired and stay the coach's.
    def self.take_back(purchase, minutes, others)
      paid = (purchase.expired_minutes - others).clamp(0, minutes)
      return 0 if paid.zero?

      cents = purchase.hour_cents * paid / 60
      purchase.assign_attributes(expired_minutes: purchase.expired_minutes - paid, earned_minutes: purchase.earned_minutes - paid,
                                 paid_out_cents: purchase.paid_out_cents - cents, settled_at: nil)
      cents
    end

    # Past their last day, with a lesson that held or holds some of it.
    def self.expired_batches(coach, now)
      CreditBatch.where(coach_profile: coach, expires_on: ...Credits.today(now)).where("minutes > paid_back_minutes")
                 .where(id: CreditUse.where(status: %w[reserved returned]).select(:credit_batch_id)).order(:expires_on, :added_at, :id)
                 .includes(:payer, :sport, coach_profile: :user, package_purchase: :card_disputes, kept_from: :card_disputes, credit_uses: { lesson: :cancellation }).to_a
    end

    def self.open_batches(coach, now)
      CreditBatch.where(coach_profile: coach).not_run_out(Credits.today(now)).where("minutes > paid_back_minutes")
                 .includes(:payer, :sport, package_purchase: :card_disputes, kept_from: :card_disputes, credit_uses: :lesson).to_a
    end

    # Bought in a package whose payment the money can go back to (or one bought where payments are
    # off: nothing was paid, so nothing goes back and the credit just ends).
    def self.paid_for?(batch)
      purchase = Kept.purchase(batch)
      !purchase.nil? && purchase.paid? && (purchase.intent_id.present? || purchase.coach_cents.zero?)
    end

    # Credit held by lessons that switching the coach's account off cancels (SwitchedOff::Booked#lessons).
    def self.coming_back(batch, now)
      batch.credit_uses.select { _1.reserved? && Lesson::OPEN_STATUSES.include?(_1.lesson.status) && _1.lesson.starts_at > now }.sum(&:minutes)
    end

    def self.one(coach, batch_id, now)
      CoachLock.with(coach) do
        # The coach is back (switched on again) since this began: their students keep their credit.
        next unless CoachProfile.where(id: coach.id).where.not(removed_at: nil).exists?

        batch = CreditBatch.lock.find(batch_id)
        purchase = Kept.purchase(batch).lock!
        minutes = unused_minutes(batch, now)
        next unless minutes.positive?

        booked = booked_uses(batch)
        row = row_for(batch, minutes, now)
        settled = purchase.settled_at || (now if batch.kept_from.nil? && last?(batch, minutes))
        batch.update!(paid_back_minutes: batch.paid_back_minutes + minutes,
                      money_back_minutes: batch.kept_from ? batch.money_back_minutes + minutes : 0)
        booked.each { _1.update!(paid_back_at: now) }
        purchase.update!(paid_back_cents: purchase.paid_back_cents + row.cents, settled_at: settled) unless batch.kept_from
        refund = send_back(coach, row, now) if row.cents.positive?
        held = stands(refund) if refund
        row.with(notice: tell(row, refund, held), waits: held.present? && held[:stands] != "too_late")
      end
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { credit_not_paid_back: "CreditBatch #{batch_id}" })
      nil
    end

    def self.send_back(coach, row, now)
      if row.wallet_cents.positive?
        CoachEarning.create!(coach_profile: coach, package_purchase: row.purchase, source: "package_paid_back",
                             amount_cents: -row.wallet_cents, earned_at: now)
        Payments::Chargeback.recover(coach, now)
      end
      row.purchase.card_refunds.create!(amount_cents: row.cents)
    end

    def self.last_told(refund)
      Notification.where(user: refund.paid.payer, kind: "package_paid_back").where("data->>'refund_id' = ?", refund.id).order(:created_at).last
    end

    # Where the money is, for the payer: "going_back", "bank_open" (their bank hasn't decided), "bank_paid" (it gave them the
    # whole payment, at once or in parts), "to_settle" (it gave part, or the refund is made at Airwallex: staff settle it), "too_late" (paid by PayNow
    # so long ago that Airwallex will most likely refuse), "settled" (they did).
    # Nil when nothing stops it and it isn't sent yet, or when it failed for another reason.
    def self.stands(refund)
      return { stands: "settled" } if refund.settled_by_hand?
      return { stands: "going_back" } if %w[sent done].include?(refund.status)
      return ({ stands: "too_late" } if refund.package_purchase.too_late_for_paynow_back?) unless Payments::Chargeback.why_no_refund(refund)

      disputes = refund.paid.card_disputes
      return { stands: "bank_open" } unless disputes.all?(&:over?)

      taken = disputes.select(&:money_taken?)
      { stands: Chargeback.whole?(refund.package_purchase, taken) ? "bank_paid" : "to_settle", bank_cents: Chargeback.bank_cents(refund.package_purchase, taken) }
    end

    def self.tell(row, refund, held)
      return if Identity::Access.refused?(row.payer)

      Notify.record(user: row.payer, kind: "package_paid_back",
                    data: { coach_name: row.batch.coach_profile.user.name, sport_name: row.batch.sport.name,
                            minutes: row.minutes, amount_cents: row.cents, paynow: row.purchase.paynow? || nil,
                            promo_code: PromoCodes::Uses.free_again(row.purchase),
                            refund_id: refund&.id, **held.to_h }.compact)
    end

    # Queued first and marked after, so a notice never says an email went that didn't. A fault never stops the
    # paying back; the notice in the app stands without it.
    def self.email(notices)
      user = notices.first.user
      return unless Emails.on? && user.email.present? && !Emails.sample?(user)

      PaidBackMailer.paid_back(notices).deliver_later
      Notification.where(id: notices.map(&:id)).update_all(emailed_at: Time.current)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { paid_back_not_emailed: "User #{user&.id}" })
    end
    private_class_method :open_batches, :expired_batches, :booked_minutes, :booked_uses, :unused_minutes, :expired?, :bank_has?, :row_for, :take_back,
                         :paid_for?, :coming_back, :one, :send_back, :last_told, :stands, :tell, :email
  end
end
