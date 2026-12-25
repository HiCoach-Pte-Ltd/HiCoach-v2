module Packages
  # A renewed package pays off what the student still owes for lessons with that coach in that sport
  # (spec, "Lesson packages", auto-renew, Joshua, 11 Dec 2026): as if the credit had been there when
  # the lesson ended. Earliest lesson first, as far as the new credit goes.
  #
  # - The lesson's unpaid minutes are taken from the new credit as used credit, and the coach is paid
  #   for them at the package's rate, like any lesson paid with credit (Earn.used).
  # - HiCoach's part for its own promo code comes down with the part a card pays (PromoCodes::HicoachPays).
  # - A distance charge is always paid by card, so it stays owed; the UnpaidCharge is brought down to
  #   it. When nothing is left to pay, the UnpaidCharge is kept as paid to "credit" (a money record),
  #   the lesson reads as paid with credit, and a bank approval still open for it is let go.
  # - Not touched: lessons with another coach or in another sport, places in group classes (credit
  #   doesn't pay for them), a lesson HiCoach let part of go (Disagreements::GiveBack: its minutes would take more
  #   credit than is owed), and lessons HiCoach has already paid the coach for (covered), whose
  #   money is HiCoach's. A lesson whose late card payment is already held is left to the card
  #   (Recommended: Claude's choice, 16 Dec 2026): CardChargesJob takes it within 5 minutes.
  module PayOwed
    # Returns what was paid: [{ "starts_at" => iso8601, "minutes" => n }].
    def self.call(purchase, now:)
      batch = purchase.credit_batch
      charges = UnpaidCharge.owing.where(payer_id: purchase.payer_id, covered_at: nil).joins(:lesson)
                            .where(lessons: { coach_profile_id: purchase.coach_profile_id, sport_id: purchase.sport_id, let_go_cents: 0 })
                            .includes(:lesson).order("lessons.starts_at")
      charges.filter_map { pay(_1, batch.reload, now) }
    end

    # Under the lock of what is owed, read again there: a lesson paid meanwhile, covered by HiCoach, or with
    # money held on the card that a charge is about to take, is left as it is (Payments::Unpaid.card_paying?).
    # The charge reads what is owed under the same lock before it takes anything, so a lesson is never paid
    # with credit and by card. A bank approval still waiting, which this lets go, is locked first, in the order
    # Sync takes the two (the payment, then what is owed): Airwallex saying it went through in the same moment
    # then waits for this, and neither waits for the other for ever.
    def self.pay(charge, batch, now)
      CardPayment.where(lesson_id: charge.lesson_id, status: %w[starting needs_action]).lock.load
      charge.with_lock do
        lesson = charge.lesson
        next if charge.paid? || charge.covered? || Payments::Unpaid.card_paying?(charge)

        credit = Lessons::Payment.new(lesson, now: now).credit_minutes
        next if Credits::Settle.code_pays_the_rest?(lesson, credit) # only its distance charge is owed

        unpaid_minutes = lesson.duration_minutes - credit
        minutes = [ unpaid_minutes, batch.left_minutes ].min
        next unless minutes.positive?

        use(lesson, batch, minutes, now: now)
        cents = Lessons::Payment.new(lesson, now: now).card_cents
        if cents.zero?
          charge.update!(paid_at: now, paid_to: UnpaidCharge::CREDIT)
          let_go_approvals(lesson, now)
        else
          charge.update!(amount_cents: cents)
        end
        { "starts_at" => lesson.starts_at.iso8601, "minutes" => minutes }
      end
    end

    # Credit pays these minutes of a lesson that is over, and the coach is paid for them (also Payments::TakenEarly.pay_part).
    def self.use(lesson, batch, minutes, now:)
      use = CreditUse.create!(credit_batch: batch, lesson: lesson, minutes: minutes, status: "used")
      lesson.update_columns(reserved_credit_minutes: lesson.reserved_credit_minutes + minutes)
      Credits::Settle.keep_what_is_left(lesson, now: now)
      Earn.used(use, lesson, now: now)
      PromoCodes::HicoachPays.lower(lesson, now: now)
      PromoCodes::Uses.settle(lesson, now: now)
    end

    def self.let_go_approvals(lesson, now)
      lesson.card_payments.open.find_each { Payments::ReleaseHold.new(_1, now: now).call }
    rescue Payments::Unavailable => e
      # shortcut: an approval left open can't be charged without the student approving it, and the
      # lesson no longer asks them to. Let it go from Airwallex's dashboard if this is ever logged.
      Rails.logger.warn("Lesson #{lesson.id}: approval not let go after credit paid it: #{e.message}")
    end
    private_class_method :pay, :let_go_approvals
  end
end
