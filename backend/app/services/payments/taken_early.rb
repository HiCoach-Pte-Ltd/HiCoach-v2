module Payments
  # Money Airwallex took for a lesson where HiCoach asked it only to hold it (spec, "Money taken early", Joshua,
  # 23 Dec 2026). HiCoach keeps it: nothing goes back to the card, because sending money back can cost a fee. The one
  # exception is a distance charge for a trip nobody made (LeftOverPayment; M126).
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
  # - A distance charge that isn't due, because no trip was made, is neither the coach's nor credit: it goes back to the
  #   card (LeftOverPayment). What the lesson no longer costs, when it was made shorter while the bank's screen was open,
  #   is staff's to settle.
  # - It is less than the lesson costs, because the lesson was made longer while the bank's screen was open: it goes as a
  #   hold that no longer covers the lesson does. It is let go, which makes it credit, that credit pays its part of the
  #   lesson, and the card is held for the rest (split). Once the lesson is over, or its cancellation is charged, the rest
  #   is owed instead (pay_part). What both come to above the price of a lesson that long from the start is staff's to
  #   settle too (paid_part).
  #   So does a lesson link whose place was changed to one further away after the money was taken, when the one who paid
  #   accepts it (toward, accept).
  # - It only ever pays for a lesson of the login it came from. A lesson link can be opened by one and confirmed by
  #   another: the first then has credit.
  #
  # A place in a group class keeps its money while the class is ahead (keeps?). When the class ends the price is charged
  # from it and the rest goes back to the card (ClassCharge). There is no credit to give back, so for a place that doesn't
  # go ahead nothing is decided: the money is staff's to settle (LeftOverPayment). So is that of a booking that asks for a class.
  module TakenEarly
    SOURCE = "taken_early".freeze
    # With what comes after it when Airwallex couldn't be reached to hold the payment (Payments::OutOfReach).
    NOTHING_CHARGED = /Nothing (is|was) charged(, and nothing is wrong with [^.]+ card)?\./

    def self.for?(subject) = subject.is_a?(Lesson) && !subject.for_class?

    # Whether money just taken stays with what it was taken for: a lesson (for?), or the payer's own place in a class not settled yet.
    def self.keeps?(payment)
      place = payment.group_class_place or return for?(payment.lesson)

      place.payer_id == payment.payer_id && payment.left_over_payment.nil? && place.group_class.settled_at.nil? && !place.nothing_to_pay?
    end

    # The money taken early from the lesson's payer for it, whatever has become of it since. Nil for none, once a later
    # payment is the lesson's, or once it is credit that pays for the lesson as any credit does (split). Read from the
    # lesson's payments as they are loaded.
    def self.payment(lesson)
      last = lesson.card_payments.select { _1.payer_id == lesson.payer_id }.max_by(&:created_at)
      last if last&.taken_early_at && !split?(last)
    end

    # Behind the credit that comes back when lessons are cancelled free: "+8000" once money for one was taken, which comes
    # back as credit then too. To compare, never to show (Lessons::CancelByStudent.cost, CancelByCoach.shown).
    def self.mark(lessons) = lessons.sum { payment(_1)&.charged_cents.to_i }.then { "+#{_1}" if _1.positive? }

    # The same for one login, whoever the lesson is booked for: a new student's lesson link has no payer yet, and someone
    # else can accept it. A later try of the card that brought nothing doesn't change it.
    def self.paid_by(user, lesson)
      last = CardPayment.where(lesson_id: lesson.id, payer_id: user.id).where.not(status: %w[failed released]).order(:created_at).last
      last if last&.taken_early_at && !split?(last)
    end

    # What was agreed when the money was taken stays for the one who paid (spec, "Money taken early"). A lesson link nobody has
    # accepted is open to others too, and they pay for the place there is now, unless the coach says not to charge the
    # distance (Joshua, M242: then the lesson keeps the charge it has, and this isn't called). So when the coach moves it, the
    # lesson gets the new charge, and the money that waits for it keeps the one its payer had: the first time it is moved, as
    # another move changes nothing for them. Called before the new charge is saved.
    def self.keep_agreed(lesson)
      CardPayment.where.not(taken_early_at: nil).where(lesson: lesson, status: "held", agreed_surcharge_cents: nil)
                 .update_all(agreed_surcharge_cents: lesson.surcharge_cents, agreed_surcharge_km: lesson.surcharge_km)
    end

    # That payment of this login's, or nil: also once the money is credit and the link still open, because the card said no to
    # the rest.
    def self.agreed(user, lesson)
      return unless user && open_to_all?(lesson)

      CardPayment.where(lesson_id: lesson.id, payer_id: user.id).where.not(agreed_surcharge_cents: nil).order(:created_at).last
    end

    def self.open_to_all?(lesson) = lesson.status == "waiting_for_student" && lesson.payer_id.nil?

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
      Charge.new(lesson, now: now).call if lesson.status == "completed" || lesson.unpaid_charge
    end

    # In place of letting a hold go (ReleaseHold): a lesson going ahead keeps its money. A lesson link not confirmed
    # yet doesn't: the money was for another login or another amount than what is confirmed now, and becomes credit.
    # Under the coach's lock, as all credit is given, and with the lesson read again there. So never call it, or ReleaseHold,
    # with the payment's row held and that lock not: whoever has the lock waits for the row.
    def self.let_go(payment, now:)
      return to_staff(payment) if payment.group_class_place

      CoachLock.with(payment.lesson.coach_profile) do
        lesson = payment.lesson.reload
        unused = Credits::Settle.gone_back?(lesson) || lesson.status == "waiting_for_student" || anothers?(payment, lesson) ||
                 lesson.card_payments.where.not(id: payment.id).exists?(status: "charged")
        if unused then to_credit(payment, now: now)
        elsif short?(payment, lesson, now: now) then split(payment, now: now)
        end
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

    # A place that was given up is taken again: money taken for it before doesn't stand in the way of its new payment.
    # free: giving it up cost nothing.
    def self.taken_again(place, free:)
      place.card_payments.open.find_each do |payment|
        to_staff(payment) if free && payment.taken_early_at
        payment.left_to_staff!(now: Time.current) if payment.left_over_payment
      end
    end

    # Whether a booked lesson still ahead costs the card more than was taken: it changed while the bank's screen was open.
    def self.short?(payment, lesson, now:)
      payment.held? && lesson.status == "confirmed" && lesson.starts_at > now && !anothers?(payment, lesson) && too_little?(payment, lesson, now: now)
    end

    # Whether the lesson costs the card more than was taken, beside the credit it uses. What has gone back of it doesn't pay
    # for the lesson if it is booked again.
    def self.too_little?(payment, lesson, now:)
      beside_credit(payment, lesson, now: now).card_cents > payment.charged_cents - gone_cents(payment)
    end

    # Read afresh: money that was to go back can have come to pay since this side read it (StillHere).
    def self.gone_cents(payment)
      left = LeftOverPayment.uncached { payment.reload_left_over_payment }
      left&.card_refund_id ? left.amount_cents : 0
    end
    private_class_method :gone_cents

    # How the lesson is paid beside the payer's own credit: what it reserves, or, for a lesson link they are accepting, what
    # they have for it. No more of that than when the money was taken: what they got since is left for other lessons.
    def self.beside_credit(payment, lesson, now:)
      pays = Lessons::Payment.new(lesson, now: now, confirming: payment.payer)
      return pays unless lesson.status == "waiting_for_student"

      Lessons::Payment.new(lesson, now: now, confirming: payment.payer, credit: [ pays.credit_minutes, credit_beside(payment, lesson, now: now) ].min)
    end

    # The same money for a lesson link the one who paid is accepting, which costs more since: they picked a place further
    # away. What accepting does with it (accept), said before (LessonLinks::Page).
    # minutes: of the lesson, that it pays for. left_cents: what is left over of it. rest: how the lesson is then paid.
    # spare: not all of it is for this lesson, as they have credit that pays for it too.
    Toward = Data.define(:minutes, :left_cents, :rest, :spare)

    def self.toward(payment, lesson, now:)
      minutes, left = paid_part(payment, lesson, now: now)
      credit = Lessons::Payment.new(lesson, now: now, confirming: payment.payer).credit_minutes + minutes
      Toward.new(minutes: minutes, left_cents: left, spare: credit > lesson.duration_minutes,
                 rest: Lessons::Payment.new(lesson, now: now, confirming: payment.payer, credit: [ credit, lesson.duration_minutes ].min))
    end

    # The credit pays its part once the lesson is booked, as any credit of theirs does; the card is held for the rest first.
    def self.accept(payment, now:) = CoachLock.with(payment.lesson.coach_profile) { to_credit(payment, now: now, goes_ahead: true) }

    # The card's hold for the rest is CardHoldsJob's, as for any lesson.
    def self.split(payment, now:)
      to_credit(payment, now: now, goes_ahead: true)
      Credits::Settle.new(payment.lesson.reload, now: now).call
    end
    private_class_method :split

    # The money is less than the lesson, now over, costs: as credit it pays its part, the coach is paid for that part, and
    # what wasn't taken is owed (UnpaidCharge). The card isn't asked for it by itself: the student approved less.
    # Nil when HiCoach has paid the coach for all of it meanwhile (Unpaid.cover): the money is then HiCoach's (Charge#keep).
    def self.pay_part(payment, now:)
      lesson = payment.lesson
      CoachLock.with(lesson.coach_profile) do
        # The payment, then what is owed: the order Sync takes them in.
        payment.lock!
        next if lesson.reload_unpaid_charge&.lock!&.covered?

        to_credit(payment, now: now, goes_ahead: true) do |purchase|
          Packages::PayOwed.use(lesson.reload, purchase.credit_batch, purchase.credit_batch.minutes, now: now)
          Unpaid.rest(lesson, payment, now: now)
        end
        payment
      end
    end

    # For a lesson that is over and booked again (Disagreements::ChargeAfterAll): the credit it had beside this money can be
    # in another lesson since. The money then pays its part and the card the rest, as for a lesson made longer (split).
    def self.cover(lesson, now:)
      payment = waiting(lesson)
      split(payment, now: now) if payment && too_little?(payment, lesson, now: now)
    end

    # The credit is the payer's own, who can be another login than the lesson's (a lesson link anyone can open).
    # goes_ahead: the lesson does, and this credit pays its part of it (split, pay_part). The block is given the credit's
    # purchase, when there is one, before a dispute about the money can take what isn't used of it.
    def self.to_credit(payment, now:, goes_ahead: false)
      purchase = nil
      payment.with_lock do
        next unless payment.held?

        lesson = payment.lesson
        minutes, left = if goes_ahead then paid_part(payment, lesson, now: now)
        else [ minutes_paid(payment, lesson, now: now), left_over_cents(payment, lesson, now: now) ]
        end
        payment.update!(status: "credited", settled_at: now)
        LeftOverPayment.record(payment, left, LeftOverPayment.why(payment, lesson, left, in_two: goes_ahead && lesson.status != "waiting_for_student"))
        # Credit given back for a lesson can't pay for that same lesson, and a link can still be confirmed.
        from = lesson unless goes_ahead || lesson.status == "waiting_for_student" || anothers?(payment, lesson)
        kept = payment.charged_cents - left
        purchase = hold_for_coach(payment, lesson, minutes, kept, now, from: from) if minutes.positive? && kept.positive?
        Credits::TopUp.soon(lesson) if lesson.payer_id == payment.payer_id && !goes_ahead
      end
      yield purchase if purchase && block_given?
      move_disputes(payment, purchase, now) if purchase
    end

    def self.hold_for_coach(payment, lesson, minutes, cents, now, from:)
      purchase = PackagePurchase.create!(card_payment: payment, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id,
                                         payer_id: payment.payer_id, fee_id: lesson.fee_id, price_cents: cents, charged_cents: cents,
                                         hicoach_adds_cents: PromoCodes::HicoachPays.off_credit_cents(lesson, minutes, cents),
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
      credit_instead(lesson, now: now)&.update!(lesson: nil)
      payment = comes_back(lesson, now: now) or return

      payment.with_lock do
        purchase = PackagePurchase.lock.find_by(card_payment_id: payment.id) or next
        batch = purchase.credit_batch.lock!
        next unless untouched?(payment, purchase, lesson) && enough_again?(payment, lesson, now: now)

        batch.destroy!
        purchase.reload.destroy!
        # What has gone back to the card stays gone.
        LeftOverPayment.find_by(card_payment_id: payment.id, card_refund_id: nil)&.destroy!
        payment.update!(status: "held", settled_at: nil)
      end
    end

    # The money that pays for this lesson again once it is booked again (take_back), or nil. Both parts of a lesson can
    # have been taken early: the first is its credit (split) and the second its payment.
    def self.comes_back(lesson, now:)
      booked = booked_again(lesson)
      still_credit(lesson).find { enough_again?(_1, booked, now: now) }
    end

    # The lesson as it is once it is booked again, never saved. Called off, it has no trip, and money whose distance charge
    # went back to the card would seem to pay for all of it.
    def self.booked_again(lesson)
      lesson.status == "cancelled" ? Lesson.find(lesson.id).tap { _1.status = "confirmed" } : lesson
    end
    private_class_method :booked_again

    # Whether such money still pays for all it paid for. Other credit the lesson has set aside since doesn't count: it goes
    # back to the payer once this money is the lesson's again.
    def self.enough_again?(payment, lesson, now:)
      return false if too_little?(payment, lesson, now: now)

      Lessons::Payment.new(lesson, now: now, credit: credit_beside(payment, lesson, now: now)).card_cents <= payment.charged_cents - gone_cents(payment)
    end
    private_class_method :enough_again?

    # The credit that pays for the lesson booked again in place of the money: its distance charge has gone back to the card,
    # and the lesson has a trip again. It pays as any credit does (split), and the card pays for the distance. Or nil.
    def self.credit_instead(lesson, now:)
      booked = booked_again(lesson)
      payment = still_credit(lesson).find { _1.left_over_payment&.card_refund_id && too_little?(_1, booked, now: now) }
      PackagePurchase.find_by!(card_payment_id: payment.id).credit_batch if payment
    end

    # The money taken early for this lesson that became credit nobody has touched.
    def self.still_credit(lesson)
      CardPayment.where(lesson_id: lesson.id, status: "credited", payer_id: lesson.payer_id).order(:id).select do |payment|
        purchase = PackagePurchase.find_by(card_payment_id: payment.id) unless split?(payment)
        purchase && untouched?(payment, purchase, lesson)
      end
    end
    private_class_method :still_credit

    # False when it was used, booked with, expired, paid back to the card, disputed, or the rest settled by staff.
    def self.untouched?(payment, purchase, lesson)
      purchase.credit_batch.taken_minutes.zero? && !purchase.settled? && purchase.card_disputes.none? && !payment.left_over_payment&.given_by_hand? &&
        lesson.card_payments.open.none?
    end
    private_class_method :untouched?

    # The part of the money that isn't for the lesson, when it doesn't go ahead: the distance charge, as there is no trip,
    # and what a lesson made shorter meanwhile no longer costs.
    def self.left_over_cents(payment, lesson, now:)
      pays = Lessons::Payment.new(lesson, now: now, credit: credit_beside(payment, lesson, now: now))
      [ payment.charged_cents - lesson.fee.charge_cents(pays.card_lesson_cents), 0 ].max
    end

    # The minutes of the lesson the money pays for: all of it, or what the credit used beside it left for the card.
    def self.minutes_paid(payment, lesson, now:) = lesson.duration_minutes - credit_beside(payment, lesson, now: now)

    # The part of a lesson that goes ahead the money pays for (split): the minutes, beside the credit it has, and the cents
    # that are left over. Left over is what this money and the card's rest come to above what the card would pay for a
    # lesson that long from the start: the distance charge the card pays again, when this money's own part of the lesson
    # costs less than was taken. What has gone back to the card already (gone_cents) pays for nothing here, and is left over too.
    def self.paid_part(payment, lesson, now:)
      gone = gone_cents(payment)
      cents = payment.charged_cents - gone
      whole = beside_credit(payment, lesson, now: now)
      minutes = lesson.duration_minutes - [ credit_beside(payment, lesson, now: now, trip: false), whole.credit_minutes ].max
      part = Lessons::Payment::Early.new(minutes: minutes, cents: cents, paid_minutes: minutes) if minutes.positive?
      rest = Lessons::Payment.new(lesson, now: now, confirming: payment.payer, credit: whole.credit_minutes + minutes, early: [ *whole.early, *part ])
      [ minutes, gone + (cents + rest.card_cents - whole.card_cents).clamp(0, cents) ]
    end
    private_class_method :paid_part

    # The credit the lesson uses beside this money: what it reserves now when the card's part is then what was taken,
    # else the least that leaves no more than that for the card. The distance charge is the one that was in the money: a
    # lesson link's place can change after it was taken. trip: false for money that pays for the lesson alone, and none of
    # its distance charge: only what hasn't gone back to the card.
    def self.credit_beside(payment, lesson, now:, trip: true)
      cents = payment.charged_cents - (trip ? 0 : gone_cents(payment))
      distance = trip ? payment.surcharge_cents || lesson.surcharge_cents : 0
      # As it was booked: a lesson cancelled since has no trip to charge for, and the money was taken with it.
      card = ->(minutes) { lesson.fee.charge_cents(Lessons::Payment.new(lesson, now: now, credit: minutes).card_lesson_cents + distance) }
      reserved = [ lesson.reserved_credit_minutes, lesson.duration_minutes ].min
      return reserved if card[reserved] == cents

      (0..lesson.duration_minutes).find { card[_1] <= cents } || lesson.duration_minutes
    end

    def self.taken_line(payment, whose: "your") = "#{Copy.money(payment.charged_cents)} was already taken from #{whose} card."

    # The same for a place in a class. what: what it pays for, "Mira's place" when the family has another there.
    def self.class_line(cents, what = "this class")
      "#{Copy.money(cents)} was already taken from your card. It pays for #{what}. When the class ends, what the class doesn't cost goes back to your card."
    end

    # For the student, while the lesson is ahead: "S$80 was already taken from your card. It pays for this lesson, and
    # nothing more is taken." Nil when nothing was taken early. whose: "your", or "Lisa's" for the other parent.
    def self.paid_line(lesson, whose: "your")
      taken = payment(lesson)
      return unless taken&.held?

      [ "#{taken_line(taken, whose: whose)} It pays for this lesson, and nothing more is taken.", over_line(taken, lesson, now: Time.current, whose: whose) ].compact.join(" ")
    end

    # What such money is more than the lesson costs, while the lesson is ahead. At its end (Charge) the distance charge for
    # an earlier place goes back to the card, and staff are asked about anything else, which only the one who paid reads.
    def self.over_line(payment, lesson, now:, whose: "your")
      left = payment.charged_cents - beside_credit(payment, lesson, now: now).card_cents
      return unless left.positive?

      why = LeftOverPayment.why(payment, lesson, left)
      back = why == LeftOverPayment::OTHER_PLACE && LeftOverPayment.goes_back?(payment, why)
      return unless back || whose == "your"

      "#{left_clause(left, why, to_card: back).upcase_first}#{" after the lesson" if back}."
    end

    # The same for money that is credit paying for part of the lesson (split): "S$80 was taken from your card. It is 1 h of
    # credit with Daniel now, and pays for part of this lesson." Nil for none.
    def self.split_line(lesson, whose: "your")
      early = lesson.card_payments.select { _1.payer_id == lesson.payer_id && _1.taken_early_at && split?(_1) }.max_by(&:created_at)
      credited_line(early, whose: whose) if early
    end

    # "the S$80 already taken from the card comes back as 1 h of credit", for a lesson whose cancellation isn't charged; nil as above.
    # for_payer: false for the other parent, who doesn't read what staff are asked to settle.
    # money: "it", after a sentence that said what was taken. credit_for: more about the credit, behind it.
    def self.back_clause(lesson, now:, taken: payment(lesson), for_payer: true, money: nil, credit_for: nil)
      return unless taken

      minutes = minutes_paid(taken, lesson, now: now)
      left = left_over_cents(taken, lesson, now: now)
      why = LeftOverPayment.why(taken, lesson, left)
      to_card = LeftOverPayment.goes_back?(taken, why)
      left = 0 unless for_payer || to_card
      back_words(money || "the #{Copy.money(taken.charged_cents)} already taken from the card",
                 "comes back as #{Copy.credits(minutes)}#{credit_for}", minutes, left, why, to_card: to_card)
    end

    # What isn't credit goes back to the card, or is on staff's list (LeftOverPayment), and the student is told so.
    def self.back_words(money, back, minutes, left, why, to_card:)
      rest = left_clause(left, why, to_card: to_card) if left.positive?
      return [ "#{money} doesn't come back as credit", rest&.upcase_first ].compact.join(". ") if minutes.zero?

      [ "#{money} #{back}", rest ].compact.join(", and ")
    end
    private_class_method :back_words

    # What becomes of what is left over: "the S$10 distance charge in it goes back to the card", or staff settle it.
    def self.left_clause(left, why, to_card:)
      to_card ? "#{left_words(left, why)} goes back to the card" : "HiCoach is asked to settle #{left_words(left, why)}"
    end

    # "the S$10 distance charge in it", or "the other S$80". why: staff's reason (LeftOverPayment).
    def self.left_words(left, why)
      LeftOverPayment::DISTANCES.include?(why) ? "the #{Copy.money(left)} distance charge in it" : "the other #{Copy.money(left)}"
    end

    # After the bank approved, for money that is credit already: "S$80 was taken from your card. It is 1 h of credit with
    # Daniel now, and pays for part of this lesson." With what is left over of it, which goes back to the card or is staff's to settle.
    def self.credited_line(payment, whose: "your")
      batch = PackagePurchase.find_by(card_payment_id: payment.id)&.credit_batch
      line = "#{Copy.money(payment.charged_cents)} was taken from #{whose} card."
      kept = payment.earned_from_cents
      left = payment.charged_cents - kept
      if batch
        used = ", and pays for part of this lesson" if split?(payment)
        line += " #{left.positive? ? "#{Copy.money(kept)} of it" : "It"} is #{Copy.credits(batch.minutes)} with " \
                "#{Copy.first_name(payment.lesson.coach_profile.user.name)} now#{used}."
      end
      left_over = payment.left_over_payment
      return line if left.zero? || left_over.settled? || (whose != "your" && !left_over.card_refund_id)

      rest = batch ? left_words(left, left_over.why) : "it"
      "#{line} #{left_over.card_refund_id ? "#{rest.upcase_first} goes back to the card" : "HiCoach is asked to settle #{rest}"}."
    end

    # A student's sentences about a lesson called off: when its money had been taken, what became of that money is said
    # in place of "Nothing is charged.", or after them. The same when the old app had taken it.
    def self.said(words, lesson, whose: "your", taken: (payment(lesson) if words))
      if words && lesson.old_app_money_back?
        return words.include?(Copy.old_app_money_back) ? words : in_place(words, Copy.old_app_money_back)
      end
      return checked(words, lesson) unless words && taken&.status == "credited"

      yours = whose == "your"
      in_place(words, [ came_back_line(taken, whose: whose, settling: yours), (PromoCodes::Uses.kept_line(lesson) if yours) ].compact.join(" "))
    end

    # Whether the lesson's money had been taken and is credit now. The coach and staff read that beside the payment, so
    # what they read about the cancellation leaves out that nothing is charged.
    def self.came_back?(lesson) = payment(lesson)&.status == "credited"

    # The credit that money taken early came back as, once another payment is the lesson's: charged after all
    # (Disagreements::ChargeAfterAll) while that credit was in another lesson. No part of the lesson's own payment went back.
    def self.earlier_credit(lesson)
      lesson.card_payments.any? { _1.status == "charged" } ? lesson.credit_batches.select { _1.source == SOURCE } : []
    end

    # "S$80 taken before the lesson came back as 1 h of credit", beside the lesson's own payment; nil with none.
    def self.earlier_line(lesson)
      batches = earlier_credit(lesson)
      return if batches.empty?

      "#{Copy.money(batches.sum { _1.package_purchase.price_cents })} taken before the lesson came back as #{Copy.credits(batches.sum(&:minutes))}"
    end

    # Words that say "Nothing is charged." say that HiCoach is still checking the payment while that isn't known.
    def self.checked(words, lesson) = words && unsure?(lesson) ? words.sub(NOTHING_CHARGED, CardPayment::STILL_CHECKING) : words

    # Whether it isn't known yet that nothing was taken for a lesson called off. One called off for its payment, or because
    # the coach didn't show up, also counts a payment the bank may have approved (CardPayment.still_checking?), but not when
    # it wasn't approved in time: the bank was asked first (AskApprovals).
    def self.unsure?(lesson)
      cancellation = lesson.cancellation if lesson.card_payments.any?
      return false if cancellation&.not_approved? || cancellation&.approval_shut?

      %w[failed_hold coach_no_show].include?(cancellation&.reason) ? CardPayment.still_checking?(lesson) : CardPayment.maybe_taken?(lesson)
    end

    # line in place of "Nothing is charged.", or after the words.
    def self.in_place(words, line) = words.sub(NOTHING_CHARGED, line).then { _1 == words ? "#{words} #{line}" : _1 }

    # "The S$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel.", for a payment that is credit now.
    # settling: false for the other parent, who doesn't read what staff settle with the one who paid.
    def self.came_back_line(taken, whose: "your", settling: true)
      lesson = taken.lesson
      minutes = PackagePurchase.find_by(card_payment_id: taken.id)&.credit_batch&.minutes.to_i
      left_over = LeftOverPayment.find_by(card_payment_id: taken.id)
      left_over = nil unless settling || left_over&.card_refund_id
      if left_over&.settled?
        # With no credit from it, the money would read as lost.
        settled = "HiCoach has settled #{left_words(left_over.amount_cents, left_over.why)}." if minutes.zero?
        left_over = nil
      end
      line = back_words("The #{Copy.money(taken.charged_cents)} already taken from #{whose} card",
                        "came back as #{Copy.credits(minutes)} for booked or new lessons with #{Copy.first_name(lesson.coach_profile.user.name)}", minutes,
                        left_over&.amount_cents.to_i, left_over&.why, to_card: left_over&.card_refund_id) + "."
      [ line, settled ].compact.join(" ")
    end
  end
end
