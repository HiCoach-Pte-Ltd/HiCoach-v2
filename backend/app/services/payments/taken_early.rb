module Payments
  # Money Airwallex took for a lesson where HiCoach asked it only to hold it (spec, "Money taken early", Joshua,
  # 23 Dec 2026). HiCoach keeps it: nothing goes back to the card, because sending money back can cost a fee.
  #
  # - It pays for the lesson. The CardPayment is "held", with taken_early_at set and charged_cents what was taken, so
  #   everything that asks whether the lesson has its money finds it: no hold is placed and nothing more is taken.
  #   What was agreed when it was taken stays: credit the payer gets later is left for their other lessons
  #   (Credits::Settle), a new place doesn't change the distance charge (Lessons::EditDetails), and staff can't
  #   change the length (Admin::ChangeLesson).
  # - The lesson ends, or its cancellation is charged: the payment becomes "charged" and the coach earns what a hold
  #   would have brought (Charge). Airwallex isn't asked for anything.
  # - The lesson doesn't go ahead and isn't charged: the payment becomes "credited" and the payer gets the minutes it
  #   paid for as credit with that coach for that sport (to_credit). One payment pays the coach once: HiCoach holds the
  #   money, and the coach is paid from it as the credit is used, what the lesson would have brought them in all. It is
  #   recorded as a "Paid per lesson" package is (PackagePurchase), so credit past its last day, a coach who is removed and
  #   a dispute with the bank go as they do for one (Packages::Earn, PayBack and Chargeback). If the lesson
  #   is booked again (a holiday taken back, a disagreement decided for the coach) that credit is its money again,
  #   unless anything has become of it by then: the credit is then left, and the card pays as usual.
  # - A distance charge that isn't due, because no trip was made, is neither the coach's nor credit: staff are asked to
  #   settle it (LeftOverPayment).
  #
  # Only for lessons. A place in a group class, or a booking that asks for one, has no credit to give back, and what
  # happens to its money isn't decided: Sync tells staff.
  module TakenEarly
    SOURCE = "taken_early".freeze
    NOTHING_CHARGED = /Nothing (is|was) charged\./

    def self.for?(subject) = subject.is_a?(Lesson) && !subject.for_class?

    # The money taken early for this lesson, whatever has become of it since; nil for none. Read from the lesson's
    # payments as they are loaded.
    def self.payment(lesson) = lesson.card_payments.find(&:taken_early_at)

    # The same while it still waits for the lesson.
    def self.waiting(lesson) = CardPayment.where.not(taken_early_at: nil).find_by(lesson_id: lesson.id, status: "held")

    # Called by Sync, with the payment locked. follow comes after, without that lock.
    def self.record(payment, cents, now:)
      payment.update!(status: "held", held_at: now, taken_early_at: now, charged_cents: cents)
    end

    # What the money does now, for a lesson that was over or called off when it was found. Under the coach's lock, as
    # everything that changes the lesson is. CardHoldsJob and CardChargesJob take it up if this is cut short.
    def self.follow(payment, now:)
      lesson = payment.lesson
      CoachLock.with(lesson.coach_profile) { Credits::Settle.new(lesson.reload, now: now).call }
      Charge.new(lesson, now: now).call if lesson.status == "completed"
    end

    # In place of letting a hold go (ReleaseHold): a lesson going ahead keeps its money. A lesson link not confirmed
    # yet doesn't: the money was for another login or another amount than what is confirmed now, and becomes credit.
    def self.let_go(payment, now:)
      lesson = payment.lesson.reload
      unused = Credits::Settle.gone_back?(lesson) || lesson.status == "waiting_for_student" ||
               lesson.card_payments.where.not(id: payment.id).exists?(status: "charged")
      to_credit(payment, now: now) if unused
    end

    # The credit is the payer's own, who can be another login than the lesson's (a lesson link anyone can open).
    def self.to_credit(payment, now:)
      purchase = nil
      payment.with_lock do
        next unless payment.held?

        lesson = payment.lesson
        minutes = minutes_paid(lesson, payment.charged_cents, now: now)
        distance = distance_cents(lesson, payment.charged_cents, now: now)
        payment.update!(status: "credited", settled_at: now)
        LeftOverPayment.record(payment, distance, LeftOverPayment::DISTANCE)
        purchase = hold_for_coach(payment, lesson, minutes, payment.charged_cents - distance, now) if minutes.positive?
        Credits::TopUp.soon(lesson) if lesson.payer_id == payment.payer_id
      end
      move_disputes(payment, purchase, now) if purchase
    end

    def self.hold_for_coach(payment, lesson, minutes, cents, now)
      purchase = PackagePurchase.create!(card_payment: payment, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id,
                                         payer_id: payment.payer_id, fee_id: lesson.fee_id, price_cents: cents, charged_cents: cents,
                                         expiry_weeks: Credits::GIVEN_BACK_LASTS.in_weeks.to_i, payout: "per_lesson", status: "paid", paid_at: payment.taken_early_at,
                                         intent_id: payment.intent_id)
      # Credit given back for a lesson can't pay for that same lesson, and a link can still be confirmed.
      purchase.create_credit_batch!(payer_id: payment.payer_id, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id, source: SOURCE,
                                    minutes: minutes, added_at: now, expires_on: Credits.given_back_expires_on(now),
                                    lesson: (lesson unless lesson.status == "waiting_for_student"))
      Packages::Earn.bought(purchase, now: now)
      purchase
    end
    private_class_method :hold_for_coach

    # The bank was asked about it while it still waited for the lesson: from here the dispute is the credit's.
    def self.move_disputes(payment, purchase, now)
      moved = CardDispute.where(card_payment_id: payment.id).update_all(card_payment_id: nil, package_purchase_id: purchase.id, updated_at: now)
      Packages::Chargeback.settle(purchase, now: now) if moved.positive?
    end
    private_class_method :move_disputes

    # The lesson is booked again (Credits::Settle). A payment that opened for it meanwhile is left to pay for it.
    def self.take_back(lesson)
      payment = CardPayment.find_by(lesson_id: lesson.id, status: "credited") or return
      payment.with_lock do
        purchase = PackagePurchase.lock.find_by(card_payment_id: payment.id) or next
        batch = purchase.credit_batch.lock!
        left_over = LeftOverPayment.find_by(card_payment_id: payment.id)
        # Used, booked with, expired, paid back to the card, disputed, or its distance charge settled by staff.
        next if batch.taken_minutes.positive? || purchase.settled? || purchase.card_disputes.any? || left_over&.settled? ||
                lesson.card_payments.open.exists?

        batch.destroy!
        purchase.reload.destroy!
        left_over&.destroy!
        payment.update!(status: "held", settled_at: nil)
      end
    end

    # The part of the money that was for the distance charge, when the lesson doesn't go ahead and so has no trip.
    def self.distance_cents(lesson, cents, now:)
      return 0 unless lesson.surcharge_cents.positive?

      payment = Lessons::Payment.new(lesson, now: now, credit: credit_beside(lesson, cents, now: now))
      [ cents - lesson.fee.charge_cents(payment.card_lesson_cents), 0 ].max
    end

    # The minutes of the lesson the money pays for: all of it, or what the credit used beside it left for the card.
    def self.minutes_paid(lesson, cents, now:) = lesson.duration_minutes - credit_beside(lesson, cents, now: now)

    # The credit the lesson uses beside this money: what it reserves now when the card's part is then what was taken,
    # else the least that leaves no more than that for the card.
    def self.credit_beside(lesson, cents, now:)
      # As it was booked: a lesson cancelled since has no trip to charge for, and the money was taken with it.
      card = ->(minutes) { lesson.fee.charge_cents(Lessons::Payment.new(lesson, now: now, credit: minutes).card_lesson_cents + lesson.surcharge_cents) }
      reserved = [ lesson.reserved_credit_minutes, lesson.duration_minutes ].min
      return reserved if card[reserved] == cents

      (0..lesson.duration_minutes).find { card[_1] <= cents } || lesson.duration_minutes
    end

    # For the student, while the lesson is ahead: "S$80 was already taken from your card. It pays for this lesson, and
    # nothing more is taken." Nil when nothing was taken early. whose: "your", or "Lisa's" for the other parent.
    def self.paid_line(lesson, whose: "your")
      taken = payment(lesson)
      return unless taken&.held?

      "#{Copy.money(taken.charged_cents)} was already taken from #{whose} card. It pays for this lesson, and nothing more is taken."
    end

    # "the S$80 already taken from the card comes back as 1 h of credit", for a lesson whose cancellation isn't charged; nil as above.
    def self.back_clause(lesson, now:)
      taken = payment(lesson) or return

      minutes = minutes_paid(lesson, taken.charged_cents, now: now)
      back_words("the #{Copy.money(taken.charged_cents)} already taken from the card", "comes back as #{Copy.credits(minutes)}", minutes,
                 distance_cents(lesson, taken.charged_cents, now: now))
    end

    # The distance charge in it isn't credit: it is on staff's list (LeftOverPayment), and the student is told so.
    def self.back_words(money, back, minutes, distance)
      looked_at = "HiCoach is asked to settle the #{Copy.money(distance)} distance charge in it" if distance.positive?
      return "#{money} doesn't come back as credit. #{looked_at}" if minutes.zero?

      [ "#{money} #{back}", looked_at ].compact.join(", and ")
    end
    private_class_method :back_words

    # A student's sentences about a lesson called off: when its money had been taken, what became of that money is said
    # in place of "Nothing is charged.", or after them.
    def self.said(words, lesson, whose: "your")
      taken = payment(lesson) if words
      return words unless taken&.status == "credited"

      minutes = CreditBatch.find_by(lesson_id: lesson.id, source: SOURCE)&.minutes.to_i
      left_over = LeftOverPayment.open.find_by(card_payment_id: taken.id)&.amount_cents.to_i
      back = back_words("The #{Copy.money(taken.charged_cents)} already taken from #{whose} card",
                        "came back as #{Copy.credits(minutes)} to book with #{Copy.first_name(lesson.coach_profile.user.name)}", minutes, left_over) + "."
      words.sub(NOTHING_CHARGED, back).then { _1 == words ? "#{words} #{back}" : _1 }
    end
  end
end
