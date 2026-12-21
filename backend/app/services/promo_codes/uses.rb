module PromoCodes
  # A login's use of a code (spec, "Promo codes", rules 13 and 14): counted when the request is sent, on the
  # lesson or weekly lesson it was sent for, and given back when that request is declined or lapses or the
  # lesson is cancelled free. On a package: counted when the purchase is made, and given back when its payment
  # fails or is given up (spec, "A coach's code on a package").
  module Uses
    # Refuses a login that has used the code, and a code used as often as it allows.
    def self.refuse_if_spent!(code, payer)
      raise Refused, "You've already used #{code.code}." if code.uses.counted.exists?(user_id: payer.id)
      raise Refused, "#{code.code} has been used as many times as it allows." if code.max_uses && code.uses.counted.count >= code.max_uses
    end

    # What a use is counted on, and its column in PromoCodeUse.
    ON = { Lesson => :lesson, RecurringSeries => :recurring_series, PackagePurchase => :package_purchase }.freeze

    # Counts the payer's use and puts the code on the lesson, weekly lesson or package purchase. Run it inside
    # the booking's transaction. The code's row is locked first, so two bookings at once can't both take its
    # last use.
    def self.count!(code, payer:, on:)
      code.lock!
      refuse_if_spent!(code, payer)
      code.uses.create!(user: payer, ON.fetch(on.class) => on)
      on.update!(promo_code: code)
    rescue ActiveRecord::RecordNotUnique
      raise Refused, "You've already used #{code.code}."
    end

    # A lesson's status changed. Declined, or cancelled with no charge: its use is given back. Back on after
    # that: counted again, unless the login has used the code somewhere else since (the code stays on the
    # lesson all the same, rule 15).
    def self.settle(lesson, now: Time.current)
      use = PromoCodeUse.find_by(lesson_id: lesson.id) if lesson.promo_code_id
      return unless use

      if lesson.status == "declined" || (lesson.status == "cancelled" && !Cancellation.find_by(lesson_id: lesson.id)&.charged?)
        use.update!(given_back_at: now) unless use.given_back_at
      elsif use.given_back_at && Lesson::OPEN_STATUSES.include?(lesson.status)
        count_again(use)
      end
    end

    # A weekly request that was declined, lapsed or taken back before the coach accepted it.
    def self.settle_series(series, now: Time.current)
      return unless series.status_before_last_save == "waiting_for_coach" && %w[declined cancelled].include?(series.status)

      PromoCodeUse.counted.where(recurring_series_id: series.id).update_all(given_back_at: now, updated_at: now)
    end

    # A package purchase's status changed. A payment that failed, was given up or was replaced by a newer try
    # gives its use back; one that is paid keeps it for good.
    def self.settle_purchase(purchase, now: Time.current)
      return unless purchase.promo_code_id && purchase.status == "failed"

      PromoCodeUse.counted.where(package_purchase_id: purchase.id).update_all(given_back_at: now, updated_at: now)
    end

    def self.count_again(use)
      PromoCodeUse.transaction(requires_new: true) { use.update!(given_back_at: nil) }
    rescue ActiveRecord::RecordNotUnique
      nil
    end
    private_class_method :count_again
  end
end
