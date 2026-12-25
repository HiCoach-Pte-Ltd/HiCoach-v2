module Packages
  # The coach's money for a package a student bought (spec, "Package money" and "Rounding a credit's
  # value"): the price less HiCoach's fee, which is taken once, on the payment.
  #
  # - Paid upfront: all of it goes into the wallet when the student pays (package_upfront).
  # - Paid per lesson: it goes in as the credit is used (package_credit_used, with the lesson, so it
  #   is pending for that lesson's 48 hours like a lesson charge). An hour of credit is worth the
  #   money divided by the package's hours, rounded down to the cent; part of an hour is worth that
  #   part. Credit that expires unused pays the coach what was still held for it
  #   (package_credit_expired), the day after its last day. The cents left over by the rounding go
  #   with the last of the credit, so the coach always receives the whole amount.
  #
  # Credit for money taken early (Payments::TakenEarly) is paid for in the same way, as "Paid per lesson".
  # When one of HiCoach's promo codes had made that money smaller, HiCoach adds its part as the credit is used
  # (PromoCodes::HicoachPays.for_credit).
  #
  # Nothing is owed for a purchase on a site where payments are off: no money was taken.
  #
  # Credit paid back to the student because the coach was removed (PayBack) never pays the coach: it
  # counts towards the package being finished, and its money is no longer held.
  module Earn
    # The student has just paid.
    def self.bought(purchase, now:)
      cents = purchase.coach_cents
      if purchase.upfront? && cents.positive?
        CoachEarning.create!(coach_profile: purchase.coach_profile, package_purchase: purchase, source: "package_upfront",
                             amount_cents: cents, earned_at: now)
      end
      return unless purchase.upfront? || cents.zero?

      purchase.update!(paid_out_cents: purchase.upfront? ? cents : 0, earned_minutes: purchase.minutes, settled_at: now)
    end

    # A lesson has just used this part of a batch of credit (Credits::Settle).
    def self.used(credit_use, lesson, now:)
      purchase = credit_use.credit_batch.package_purchase or return
      purchase.with_lock do
        minutes = credit_use.minutes - paid_as_expired(purchase, credit_use)
        pay(purchase, minutes, source: "package_credit_used", lesson: lesson, now: now) if minutes.positive?
        PromoCodes::HicoachPays.for_credit(purchase, lesson, now: now)
      end
    end

    # The minutes the coach was paid for as expired while the lesson that now used them was cancelled: it was booked
    # again since (Credits::Settle.still_booked). They count as used from here on.
    def self.paid_as_expired(purchase, credit_use)
      minutes = (purchase.expired_minutes - CreditBatch.find(credit_use.credit_batch_id).left_minutes).clamp(0, credit_use.minutes)
      purchase.update!(expired_minutes: purchase.expired_minutes - minutes) if minutes.positive?
      minutes
    end

    # Once a day: credit past its last day that nobody used or has booked with pays the coach. Not what goes back to the
    # student of a removed coach (PayBack.booked_in_time).
    def self.expired(now:)
      CreditBatch.where.not(package_purchase_id: nil).where(expires_on: ...Credits.today(now))
                 .where(package_purchase_id: PackagePurchase.paid.where(settled_at: nil).select(:id))
                 .includes(:package_purchase).find_each do |batch|
        expire(batch, now: now)
      rescue StandardError => e
        # Whatever is wrong with one package, the rest are still paid.
        Rails.error.report(e, handled: true, context: { expired_credit_not_paid: "PackagePurchase #{batch.package_purchase_id}" })
      end
    end

    # The same for one batch bought in a package or with money taken early: what is past its last day and not paid for yet.
    def self.expire(batch, now:)
      # Counted under the purchase's lock: of two runs at once, the second finds what the first paid for.
      # Else it would pay again, out of the money for credit a booked lesson still holds.
      paid = batch.package_purchase.with_lock do
        purchase = batch.reload.package_purchase
        minutes = batch.left_minutes - purchase.expired_minutes - PayBack.booked_in_time(batch)
        pay(purchase, minutes, source: "package_credit_expired", lesson: nil, now: now, expired: true) if minutes.positive?
        minutes.positive?
      end
      # While the payer's bank has the payment HiCoach keeps no fee on what was just paid either (M237). After the lock:
      # settling takes the coach's lock first.
      Chargeback.follow([ batch.package_purchase_id ], now: now) if paid
    end

    def self.pay(purchase, minutes, source:, lesson:, now:, expired: false)
      purchase.with_lock do
        next if !purchase.paid? || purchase.settled?

        earned = purchase.earned_minutes + minutes
        last = earned + purchase.credit_batch.paid_back_minutes >= purchase.minutes
        held = purchase.coach_cents - purchase.paid_out_cents - purchase.paid_back_cents
        cents = last ? held : purchase.hour_cents * minutes / 60
        if cents.positive?
          CoachEarning.create!(coach_profile: purchase.coach_profile, lesson: lesson, package_purchase: purchase, source: source,
                               amount_cents: cents, earned_at: now)
        end
        purchase.update!(earned_minutes: earned, paid_out_cents: purchase.paid_out_cents + cents,
                         expired_minutes: purchase.expired_minutes + (expired ? minutes : 0), settled_at: (now if last))
      end
    end
    private_class_method :pay, :paid_as_expired
  end
end
