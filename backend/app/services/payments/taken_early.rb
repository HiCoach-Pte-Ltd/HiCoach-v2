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
  #   settle it (LeftOverPayment). So is what the lesson no longer costs, when it was made shorter while the bank's screen
  #   was open.
  # - It is less than the lesson costs, because the lesson was made longer while the bank's screen was open: it goes as a
  #   hold that no longer covers the lesson does. It is let go, which makes it credit, that credit pays its part of the
  #   lesson, and the card is held for the rest (split). What both then come to above the price of a lesson that long from
  #   the start is staff's to settle too (paid_part).
  # - It only ever pays for a lesson of the login it came from. A lesson link can be opened by one and confirmed by
  #   another: the first then has credit.
  #
  # A place in a group class keeps its money while the class is ahead (keeps?). When the class ends the price is charged
  # from it and the rest goes back to the card (ClassCharge). There is no credit to give back, so for a place that doesn't
  # go ahead nothing is decided: the money is staff's to settle (LeftOverPayment). So is that of a booking that asks for a class.
  module TakenEarly
    SOURCE = "taken_early".freeze
    NOTHING_CHARGED = /Nothing (is|was) charged\./

    def self.for?(subject) = subject.is_a?(Lesson) && !subject.for_class?

    # Whether money just taken stays with what it was taken for: a lesson (for?), or the payer's own place in a class not settled yet.
    def self.keeps?(payment)
      place = payment.group_class_place or return for?(payment.lesson)

      place.payer_id == payment.payer_id && !place.monthly && payment.left_over_payment.nil? && place.group_class.settled_at.nil? &&
        (place.late? || (place.status != "cancelled" && place.group_class.status == "open"))
    end

    # The money taken early from the lesson's payer for it, whatever has become of it since. Nil for none, once a later
    # payment is the lesson's, or once it is credit that pays for the lesson as any credit does (split). Read from the
    # lesson's payments as they are loaded.
    def self.payment(lesson)
      last = lesson.card_payments.select { _1.payer_id == lesson.payer_id }.max_by(&:created_at)
      last if last&.taken_early_at && !split?(last)
    end

    # The same for one login, whoever the lesson is booked for: a new student's lesson link has no payer yet, and someone
    # else can accept it.
    def self.paid_by(user, lesson)
      last = CardPayment.where(lesson_id: lesson.id, payer_id: user.id).order(:created_at).last
      last if last&.taken_early_at && !split?(last)
    end

    def self.split?(payment) = payment.status == "credited" && split_uses(payment.lesson_id).exists?(package_purchases: { card_payment_id: payment.id })

    # What the lesson uses, or used, of credit that is money taken early for this same lesson.
    def self.split_uses(lesson_id)
      CreditUse.where(lesson_id: lesson_id).joins(credit_batch: { package_purchase: :card_payment })
               .where("card_payments.lesson_id = credit_uses.lesson_id")
    end

    # The same while it still waits for the lesson.
    def self.waiting(lesson) = unspent(lesson)&.then { _1 unless anothers?(_1, lesson) }

    # Money taken early that nothing has become of yet, whoever's it is.
    def self.unspent(lesson) = CardPayment.about(lesson).where.not(taken_early_at: nil).find_by(status: "held")

    # Whether the lesson was booked by another login than the one who paid. Nobody's yet: a lesson link not confirmed.
    def self.anothers?(payment, lesson) = lesson.payer_id.present? && payment.payer_id != lesson.payer_id

    # Called by Sync, with the payment locked. follow comes after, without that lock.
    def self.record(payment, cents, now:)
      payment.update!(status: "held", held_at: now, taken_early_at: now, charged_cents: cents)
    end

    # What the money does now, for a lesson that was over or called off when it was found. Under the coach's lock, as
    # everything that changes the lesson is. CardHoldsJob and CardChargesJob take it up if this is cut short.
    def self.follow(payment, now:)
      lesson = payment.lesson
      CoachLock.with(lesson.coach_profile) do
        Credits::Settle.new(lesson.reload, now: now).call
        split(payment, now: now) if short?(payment.reload, lesson, now: now)
      end
      Charge.new(lesson, now: now).call if lesson.status == "completed"
    end

    # In place of letting a hold go (ReleaseHold): a lesson going ahead keeps its money. A lesson link not confirmed
    # yet doesn't: the money was for another login or another amount than what is confirmed now, and becomes credit.
    def self.let_go(payment, now:)
      return to_staff(payment) if payment.group_class_place

      lesson = payment.lesson.reload
      unused = Credits::Settle.gone_back?(lesson) || lesson.status == "waiting_for_student" || anothers?(payment, lesson) ||
               lesson.card_payments.where.not(id: payment.id).exists?(status: "charged")
      if unused then to_credit(payment, now: now)
      elsif short?(payment, lesson, now: now) then CoachLock.with(lesson.coach_profile) { split(payment, now: now) }
      end
    end

    # A place that doesn't go ahead: the payment is again what it was before the money came.
    def self.to_staff(payment)
      payment.with_lock do
        next unless payment.held?

        LeftOverPayment.record(payment, payment.charged_cents, LeftOverPayment::ONLY_HELD)
        payment.update!(status: "needs_action", taken_early_at: nil, charged_cents: nil)
      end
    end
    private_class_method :to_staff

    # Whether a booked lesson still ahead costs the card more than was taken: it changed while the bank's screen was open.
    def self.short?(payment, lesson, now:)
      payment.held? && lesson.status == "confirmed" && lesson.starts_at > now && !anothers?(payment, lesson) && too_little?(payment, lesson, now: now)
    end

    # Whether the lesson costs the card more than was taken, beside the credit it reserves.
    def self.too_little?(payment, lesson, now:) = Lessons::Payment.new(lesson, now: now).card_cents > payment.charged_cents

    # The card's hold for the rest is CardHoldsJob's, as for any lesson.
    def self.split(payment, now:)
      to_credit(payment, now: now, goes_ahead: true)
      Credits::Settle.new(payment.lesson.reload, now: now).call
    end
    private_class_method :split

    # The credit is the payer's own, who can be another login than the lesson's (a lesson link anyone can open).
    # goes_ahead: the lesson does, and this credit pays its part of it (split).
    def self.to_credit(payment, now:, goes_ahead: false)
      purchase = nil
      payment.with_lock do
        next unless payment.held?

        lesson = payment.lesson
        minutes, left = if goes_ahead then paid_part(lesson, payment.charged_cents, now: now)
        else [ minutes_paid(lesson, payment.charged_cents, now: now), left_over_cents(lesson, payment.charged_cents, now: now) ]
        end
        payment.update!(status: "credited", settled_at: now)
        LeftOverPayment.record(payment, left, goes_ahead ? LeftOverPayment::IN_TWO : LeftOverPayment.why(lesson, left))
        # Credit given back for a lesson can't pay for that same lesson, and a link can still be confirmed.
        from = lesson unless goes_ahead || lesson.status == "waiting_for_student" || anothers?(payment, lesson)
        kept = payment.charged_cents - left
        purchase = hold_for_coach(payment, lesson, minutes, kept, now, from: from) if minutes.positive? && kept.positive?
        Credits::TopUp.soon(lesson) if lesson.payer_id == payment.payer_id && !goes_ahead
      end
      move_disputes(payment, purchase, now) if purchase
    end

    def self.hold_for_coach(payment, lesson, minutes, cents, now, from:)
      purchase = PackagePurchase.create!(card_payment: payment, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id,
                                         payer_id: payment.payer_id, fee_id: lesson.fee_id, price_cents: cents, charged_cents: cents,
                                         expiry_weeks: Credits::GIVEN_BACK_LASTS.in_weeks.to_i, payout: "per_lesson", status: "paid", paid_at: payment.taken_early_at,
                                         intent_id: payment.intent_id)
      purchase.create_credit_batch!(payer_id: payment.payer_id, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id, source: SOURCE,
                                    minutes: minutes, added_at: now, expires_on: Credits.given_back_expires_on(now), lesson: from)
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

    # The lesson is booked again (Credits::Settle). A payment that opened for it meanwhile is left to pay for it. Only for
    # the payer's own money: when another login confirms a lesson link, the first keeps the credit.
    # Nor for a lesson that costs more: there it pays its part as credit (split), and did if it was split before.
    def self.take_back(lesson, now:)
      payment = CardPayment.find_by(lesson_id: lesson.id, status: "credited", payer_id: lesson.payer_id) or return
      return if split?(payment)

      payment.with_lock do
        purchase = PackagePurchase.lock.find_by(card_payment_id: payment.id) or next
        batch = purchase.credit_batch.lock!
        left_over = LeftOverPayment.find_by(card_payment_id: payment.id)
        # Used, booked with, expired, paid back to the card, disputed, or the rest settled by staff.
        next if batch.taken_minutes.positive? || purchase.settled? || purchase.card_disputes.any? || left_over&.settled? ||
                lesson.card_payments.open.exists? || too_little?(payment, lesson, now: now)

        batch.destroy!
        purchase.reload.destroy!
        left_over&.destroy!
        payment.update!(status: "held", settled_at: nil)
      end
    end

    # The part of the money that isn't for the lesson, when it doesn't go ahead: the distance charge, as there is no trip,
    # and what a lesson made shorter meanwhile no longer costs.
    def self.left_over_cents(lesson, cents, now:)
      payment = Lessons::Payment.new(lesson, now: now, credit: credit_beside(lesson, cents, now: now))
      [ cents - lesson.fee.charge_cents(payment.card_lesson_cents), 0 ].max
    end

    # The minutes of the lesson the money pays for: all of it, or what the credit used beside it left for the card.
    def self.minutes_paid(lesson, cents, now:) = lesson.duration_minutes - credit_beside(lesson, cents, now: now)

    # The part of a lesson that goes ahead the money pays for (split): the minutes, beside the credit it has, and the cents
    # that are left over. Left over is what this money and the card's rest come to above what the card would pay for a
    # lesson that long from the start: the distance charge the card pays again, when this money's own part of the lesson
    # costs less than was taken.
    def self.paid_part(lesson, cents, now:)
      whole = Lessons::Payment.new(lesson, now: now)
      minutes = lesson.duration_minutes - [ credit_beside(lesson, cents, now: now, trip: false), whole.credit_minutes ].max
      part = Lessons::Payment::Early.new(minutes: minutes, cents: cents, paid_minutes: minutes) if minutes.positive?
      rest = Lessons::Payment.new(lesson, now: now, credit: whole.credit_minutes + minutes, early: [ *whole.early, *part ])
      [ minutes, (cents + rest.card_cents - whole.card_cents).clamp(0, cents) ]
    end
    private_class_method :paid_part

    # The credit the lesson uses beside this money: what it reserves now when the card's part is then what was taken,
    # else the least that leaves no more than that for the card. trip: false for money that pays for the lesson alone,
    # and none of its distance charge.
    def self.credit_beside(lesson, cents, now:, trip: true)
      distance = trip ? lesson.surcharge_cents : 0
      # As it was booked: a lesson cancelled since has no trip to charge for, and the money was taken with it.
      card = ->(minutes) { lesson.fee.charge_cents(Lessons::Payment.new(lesson, now: now, credit: minutes).card_lesson_cents + distance) }
      reserved = [ lesson.reserved_credit_minutes, lesson.duration_minutes ].min
      return reserved if card[reserved] == cents

      (0..lesson.duration_minutes).find { card[_1] <= cents } || lesson.duration_minutes
    end

    def self.taken_line(payment, whose: "your") = "#{Copy.money(payment.charged_cents)} was already taken from #{whose} card."

    # For the student, while the lesson is ahead: "S$80 was already taken from your card. It pays for this lesson, and
    # nothing more is taken." Nil when nothing was taken early. whose: "your", or "Lisa's" for the other parent.
    def self.paid_line(lesson, whose: "your")
      taken = payment(lesson)
      return unless taken&.held?

      "#{taken_line(taken, whose: whose)} It pays for this lesson, and nothing more is taken."
    end

    # "the S$80 already taken from the card comes back as 1 h of credit", for a lesson whose cancellation isn't charged; nil as above.
    def self.back_clause(lesson, now:, taken: payment(lesson))
      return unless taken

      minutes = minutes_paid(lesson, taken.charged_cents, now: now)
      back_words("the #{Copy.money(taken.charged_cents)} already taken from the card", "comes back as #{Copy.credits(minutes)}", minutes,
                 left_over_cents(lesson, taken.charged_cents, now: now), lesson)
    end

    # What isn't credit is on staff's list (LeftOverPayment), and the student is told so.
    def self.back_words(money, back, minutes, left, lesson)
      part = LeftOverPayment.why(lesson, left) == LeftOverPayment::DISTANCE ? "the #{Copy.money(left)} distance charge in it" : "the other #{Copy.money(left)}"
      looked_at = "HiCoach is asked to settle #{part}" if left.positive?
      return "#{money} doesn't come back as credit. #{looked_at}" if minutes.zero?

      [ "#{money} #{back}", looked_at ].compact.join(", and ")
    end
    private_class_method :back_words

    # After the bank approved, for money that is credit already: "S$80 was taken from your card. It is 1 h of credit with
    # Daniel now, and pays for part of this lesson." With what is left over of it, which staff settle.
    def self.credited_line(payment)
      batch = PackagePurchase.find_by(card_payment_id: payment.id)&.credit_batch
      line = "#{Copy.money(payment.charged_cents)} was taken from your card."
      kept = payment.earned_from_cents
      left = payment.charged_cents - kept
      if batch
        used = ", and pays for part of this lesson" if split?(payment)
        line += " #{left.positive? ? "#{Copy.money(kept)} of it" : "It"} is #{Copy.credits(batch.minutes)} with " \
                "#{Copy.first_name(payment.lesson.coach_profile.user.name)} now#{used}."
      end
      left.positive? ? "#{line} HiCoach is asked to settle #{batch ? "the other #{Copy.money(left)}" : "it"}." : line
    end

    # A student's sentences about a lesson called off: when its money had been taken, what became of that money is said
    # in place of "Nothing is charged.", or after them.
    def self.said(words, lesson, whose: "your", taken: (payment(lesson) if words))
      return words unless words && taken&.status == "credited"

      in_place(words, came_back_line(taken, whose: whose))
    end

    # Whether the lesson's money had been taken and is credit now. The coach and staff read that beside the payment, so
    # what they read about the cancellation leaves out that nothing is charged.
    def self.came_back?(lesson) = payment(lesson)&.status == "credited"

    # line in place of "Nothing is charged.", or after the words.
    def self.in_place(words, line) = words.sub(NOTHING_CHARGED, line).then { _1 == words ? "#{words} #{line}" : _1 }

    # "The S$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel.", for a payment that is credit now.
    def self.came_back_line(taken, whose: "your")
      lesson = taken.lesson
      minutes = PackagePurchase.find_by(card_payment_id: taken.id)&.credit_batch&.minutes.to_i
      left_over = LeftOverPayment.open.find_by(card_payment_id: taken.id)&.amount_cents.to_i
      back_words("The #{Copy.money(taken.charged_cents)} already taken from #{whose} card",
                 "came back as #{Copy.credits(minutes)} for booked or new lessons with #{Copy.first_name(lesson.coach_profile.user.name)}", minutes, left_over, lesson) + "."
    end
  end
end
