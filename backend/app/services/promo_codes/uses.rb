module PromoCodes
  # A login's use of a code (spec, "Promo codes", rules 13 and 14): counted when the request is sent, on the
  # lesson or weekly lesson it was sent for, and given back when that request is declined or lapses or the
  # lesson is cancelled free. On a package: counted when the purchase is made, and given back when its payment
  # fails or is given up; while the bank's approval is waited for it stays the login's, for up to 2 days
  # (spec, "A coach's code on a package").
  module Uses
    # Refuses a login that has used the code, and a code used as often as it allows. A use that sits on a
    # package payment not finished yet is said as that: it may still come back. One whose 2 days are over no longer
    # counts, though the hourly clean-up hasn't given it back yet.
    def self.refuse_if_spent!(code, payer, now:)
      counted = code.uses.counted.where.not(id: waited_out(now - Packages::Buy::GIVE_UP_AFTER).select(:id))
      mine = counted.find_by(user_id: payer.id)
      if mine && mine.package_purchase && !mine.package_purchase.paid?
        raise Refused, "#{code.code} is held for a package payment that's waiting for your bank. To use it here, go on with that " \
                       "package without the code."
      end
      raise Refused, "You've already used #{code.code}." if mine
      raise Refused, "#{code.code} has been used as many times as it allows." if code.max_uses && counted.count >= code.max_uses
    end

    # What a use is counted on, and its column in PromoCodeUse.
    ON = { Lesson => :lesson, RecurringSeries => :recurring_series, PackagePurchase => :package_purchase }.freeze

    # Counts the payer's use and puts the code on the lesson, weekly lesson or package purchase. Run it inside
    # the booking's transaction. The code's row is locked first, so two bookings at once can't both take its
    # last use.
    def self.count!(code, payer:, on:, now: Time.current)
      code.lock!
      refuse_if_spent!(code, payer, now: now)
      give_back(waited_out(now - Packages::Buy::GIVE_UP_AFTER).where(promo_code_id: code.id), now)
      code.uses.create!(user: payer, ON.fetch(on.class) => on)
      on.update!(promo_code: code)
    rescue ActiveRecord::RecordNotUnique
      raise Refused, "You've already used #{code.code}."
    end

    # A lesson's status or its credit changed. Declined, cancelled with no charge, or paid for in full by credit that
    # came after it was booked, so the code takes nothing off: its use is given back. Back on after that, or paid by
    # card again: counted again, unless the login has used the code somewhere else since (the code stays on the
    # lesson all the same, rule 15).
    def self.settle(lesson, now: Time.current)
      use = PromoCodeUse.find_by(lesson_id: lesson.id) if lesson.promo_code_id
      return unless use

      if lesson.status == "declined" || (lesson.status == "cancelled" && !Cancellation.find_by(lesson_id: lesson.id)&.charged?) ||
          takes_nothing?(lesson, now)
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

    # A package purchase's status changed. A payment that failed or was given up gives its use back; one that
    # is paid keeps it for good. Two ended tries keep it for the login's next try through the same link
    # (WAITS): one the bank wants to approve with the student, and one a newer try is replacing (the bank's
    # form opened again). The student pressed a price, and the bank's form must ask for that price.
    WAITS = %w[needs_approval replaced].freeze

    def self.settle_purchase(purchase, now: Time.current)
      return unless purchase.promo_code_id && purchase.status == "failed" && WAITS.exclude?(purchase.failure_code)

      PromoCodeUse.counted.where(package_purchase_id: purchase.id).update_all(given_back_at: now, updated_at: now)
    end

    # The use a login still holds through this link on a try that isn't finished (the bank wants to approve
    # it, or its form is open) and that a new try may take over, or nil. It may for 2 days from when the use
    # was first counted, however many tries it has moved through since: pressing the button again never
    # makes a stopped code last longer.
    def self.waiting(link, payer, now:)
      return unless payer

      PromoCodeUse.counted.joins(:package_purchase).where("promo_code_uses.created_at > ?", now - Packages::Buy::GIVE_UP_AFTER)
                  .find_by(user_id: payer.id, package_purchases: { package_link_id: link.id, status: %w[starting failed] })
    end

    # Counts the payer's use of the code on a new try at a package link (code is nil when none was typed). A
    # use the login still holds through that link (waiting) moves to the new try when it is the same code,
    # so nobody can take it in between; otherwise it is given back first. Run it inside the coach's lock.
    # The use's row is locked and read again first: the clean-up (give_back_waiting) takes no coach's lock, and
    # a use it gave back a moment ago is counted afresh, limits and all, not moved.
    def self.count_on_purchase!(code, payer:, purchase:, waiting:, now: Time.current)
      waiting = nil if waiting&.lock!&.given_back_at
      return waiting.update!(package_purchase: purchase) if waiting && waiting.promo_code_id == code&.id

      waiting&.update!(given_back_at: now)
      count!(code, payer: payer, on: purchase, now: now) if code
    end

    # Uses still held on ended tries that nobody came back for: those first counted before that time.
    # user: only that login's, when it can't come back (it closed its account).
    def self.give_back_waiting(before:, now: Time.current, user: nil)
      uses = waited_out(before)
      uses = uses.where(user_id: user.id) if user
      give_back(uses, now)
    end

    # Credit pays for the whole lesson, and the code took nothing off a part the card paid before either
    # (Payments::TakenEarly).
    def self.takes_nothing?(lesson, now)
      Lessons::Payment.new(lesson, now: now).then { _1.lesson_part_cents.zero? && _1.promo_off_in_all_cents.zero? }
    end

    def self.waited_out(before)
      PromoCodeUse.counted.where(created_at: ..before, package_purchase_id: PackagePurchase.where(status: "failed").select(:id))
    end

    def self.give_back(uses, now) = uses.update_all(given_back_at: now, updated_at: now)

    def self.count_again(use)
      PromoCodeUse.transaction(requires_new: true) { use.update!(given_back_at: nil) }
    rescue ActiveRecord::RecordNotUnique
      nil
    end
    private_class_method :waited_out, :give_back, :count_again, :takes_nothing?
  end
end
