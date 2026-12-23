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
  #   paid for as credit with that coach for that sport (to_credit). The coach earns nothing from it. If the lesson
  #   is booked again (a holiday taken back, a disagreement decided for the coach) that credit is its money again,
  #   unless some of it is used or booked with by then: the credit is then left, and the card pays as usual.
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
      payment.with_lock do
        next unless payment.held?

        lesson = payment.lesson
        payment.update!(status: "credited", settled_at: now)
        minutes = minutes_paid(lesson, payment.charged_cents, now: now)
        CreditBatch.create!(payer_id: payment.payer_id, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id, source: SOURCE,
                            minutes: minutes, added_at: now, expires_on: Credits.given_back_expires_on(now),
                            # Credit given back for a lesson can't pay for that same lesson, and a link can still be confirmed.
                            lesson: (lesson unless lesson.status == "waiting_for_student"))
        Credits::TopUp.soon(lesson) if lesson.payer_id == payment.payer_id
      end
    end

    # The lesson is booked again (Credits::Settle). A payment that opened for it meanwhile is left to pay for it.
    def self.take_back(lesson)
      batch = CreditBatch.find_by(lesson_id: lesson.id, source: SOURCE) or return
      batch.with_lock do
        payment = CardPayment.find_by(lesson_id: lesson.id, status: "credited")
        next if batch.taken_minutes.positive? || lesson.card_payments.open.exists?

        batch.destroy!
        payment.update!(status: "held", settled_at: nil)
      end
    end

    # The minutes of the lesson the money pays for: all of it, or what the credit used beside it left for the card.
    def self.minutes_paid(lesson, cents, now:) = lesson.duration_minutes - credit_beside(lesson, cents, now: now)

    # The credit the lesson uses beside this money: what it reserves now when the card's part is then what was taken,
    # else the least that leaves no more than that for the card.
    def self.credit_beside(lesson, cents, now:)
      card = ->(minutes) { Lessons::Payment.new(lesson, now: now, credit: minutes).card_cents }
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

      "the #{Copy.money(taken.charged_cents)} already taken from the card comes back as #{Copy.credits(minutes_paid(lesson, taken.charged_cents, now: now))}"
    end

    # A student's sentences about a lesson called off: when its money had been taken, what became of that money is said
    # in place of "Nothing is charged.", or after them.
    def self.said(words, lesson, whose: "your")
      batch = CreditBatch.find_by(lesson_id: lesson.id, source: SOURCE) if words && payment(lesson)
      return words unless batch

      back = "The #{Copy.money(payment(lesson).charged_cents)} already taken from #{whose} card came back as " \
             "#{Copy.credits(batch.minutes)} to book with #{Copy.first_name(lesson.coach_profile.user.name)}."
      words.sub(NOTHING_CHARGED, back).then { _1 == words ? "#{words} #{back}" : _1 }
    end
  end
end
