module Packages
  # A coach HiCoach removed pays back the package credit their students haven't used (spec, "A coach
  # who leaves" and "Package money"): the one time credit turns back into money.
  #
  # - What goes back: each unused credit's value, the package's price less HiCoach's fee divided by
  #   its hours (PackagePurchase#hour_cents), with the cents the rounding leaves, as Earn pays it to
  #   the coach. HiCoach's fee is not returned.
  # - "Paid per lesson": it is the money HiCoach still holds for that credit, so nothing comes off
  #   the wallet, and the coach is never paid for it.
  # - "Paid upfront": the coach has it already, so it comes off the wallet at once (an earning below
  #   zero, package_paid_back). A wallet with less goes below zero, as after a chargeback: withdrawals
  #   not yet sent are made smaller first (Payments::Chargeback.recover), HiCoach pays the rest, and
  #   the coach owes it.
  # - The money goes back to the card, or for PayNow the bank account, the package was paid with (a
  #   CardRefund on the purchase's payment; CardRefundsJob sends it and tries again while Airwallex can't
  #   be reached), and the credit can't be booked with any more (CreditBatch#paid_back_minutes). Airwallex
  #   sends PayNow money back for 90 days only: after that the refund fails, and staff see it.
  # - The payer is told (package_paid_back), unless their own account is switched off: the money goes
  #   back all the same. They also get one email with all of their packages in it (PaidBackMailer).
  #
  # Only credit that can still be booked with, and credit past its last day that a lesson booked in
  # time held until the removal cancelled it (booked_in_time). Other credit past its last day is the
  # coach's, as always (Earn.expired). Credit a lesson that has started still holds stays with that
  # lesson. Credit with no package payment behind it (given back for weather, by the coach or by
  # HiCoach) has no price, so it is not paid back: staff read it on the coach's page (left_out).
  #
  # Safe to run again, and by two at once: each batch is read again under the coach's lock, and what
  # is paid back is no longer left. LapseRequestsJob runs it every minute for removed coaches (sweep),
  # for credit that came back after the removal: a lesson that couldn't be cancelled at once.
  module PayBack
    # One batch of credit: the minutes unused and what goes back for them.
    # notice: what the payer was told once it is paid back; nil when nobody is told.
    Row = Data.define(:batch, :minutes, :cents, :notice) do
      def initialize(notice: nil, **rest) = super(notice: notice, **rest)

      def purchase = batch.package_purchase
      def payer = batch.payer
      # The part that comes off the coach's wallet.
      def wallet_cents = purchase.upfront? ? cents : 0
    end

    # What removing the coach now would pay back, with nothing changed: for staff, before they
    # confirm. Credit held by lessons that removing cancels counts as unused.
    def self.preview(coach, now:)
      (open_batches(coach, now) + expired_batches(coach, now)).select { paid_for?(_1) }.filter_map do |batch|
        minutes = unused_minutes(batch, now) + coming_back(batch, now)
        Row.new(batch: batch, minutes: minutes, cents: worth(batch, minutes)) if minutes.positive?
      end
    end

    # Unused credit that is not paid back, for staff: [[ batch, minutes ]].
    def self.left_out(coach, now:)
      open_batches(coach, now).reject { paid_for?(_1) }.filter_map do |batch|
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

    # Of a batch past its last day: the minutes that lessons booked in time held until the coach's removal cancelled them,
    # and that aren't paid back yet. Earn.expired leaves them for the student.
    #
    # shortcut: part of a batch paid back before its last day counts here as this part. It matters only when a lesson
    # couldn't be cancelled with the removal and the credit's last day passed before the next minute's try.
    def self.booked_in_time(batch)
      removed_at = batch.coach_profile.removed_at
      return 0 unless removed_at && paid_for?(batch)

      held = batch.credit_uses.select do |use|
        ended = use.lesson.cancellation if use.returned?
        ended&.reason == SwitchedOff::REASON && ended.cancelled_at >= removed_at
      end
      (held.sum(&:minutes) - batch.paid_back_minutes).clamp(0, batch.left_minutes)
    end

    # The minutes to pay back now.
    def self.unused_minutes(batch, now)
      batch.expires_on < Credits.today(now) ? booked_in_time(batch) : batch.left_minutes
    end

    # Past their last day, with a lesson that held or holds some of it.
    def self.expired_batches(coach, now)
      CreditBatch.where(coach_profile: coach, expires_on: ...Credits.today(now)).where("minutes > paid_back_minutes")
                 .where(id: CreditUse.where(status: %w[reserved returned]).select(:credit_batch_id)).order(:expires_on, :added_at, :id)
                 .includes(:payer, :sport, :package_purchase, :coach_profile, credit_uses: { lesson: :cancellation }).to_a
    end

    def self.open_batches(coach, now)
      CreditBatch.where(coach_profile: coach).bookable(Credits.today(now)).where("minutes > paid_back_minutes")
                 .includes(:payer, :sport, :package_purchase, credit_uses: :lesson).to_a
    end

    # Bought in a package whose payment the money can go back to (or one bought where payments are
    # off: nothing was paid, so nothing goes back and the credit just ends).
    def self.paid_for?(batch)
      purchase = batch.package_purchase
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
        purchase = batch.package_purchase.lock!
        minutes = unused_minutes(batch, now)
        next unless minutes.positive?

        row = Row.new(batch: batch, minutes: minutes, cents: worth(batch, minutes))
        settled = purchase.settled_at || (now if last?(batch, minutes))
        batch.update!(paid_back_minutes: batch.paid_back_minutes + minutes)
        purchase.update!(paid_back_cents: purchase.paid_back_cents + row.cents, settled_at: settled)
        send_back(coach, row, now) if row.cents.positive?
        row.with(notice: tell(row))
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

    def self.tell(row)
      return if Identity::Access.refused?(row.payer)

      Notify.record(user: row.payer, kind: "package_paid_back",
                    data: { coach_name: row.batch.coach_profile.user.name, sport_name: row.batch.sport.name,
                            minutes: row.minutes, amount_cents: row.cents, paynow: row.purchase.paynow? || nil }.compact)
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
    private_class_method :open_batches, :expired_batches, :unused_minutes, :paid_for?, :coming_back, :one, :send_back, :tell, :email
  end
end
