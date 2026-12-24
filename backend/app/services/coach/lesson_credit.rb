module Coach
  # What a lesson card says about the credit that pays for the lesson (spec, "Money on the lesson
  # card", 8 Dec 2026). A lesson of a package shows how far the package is, as a bar filled up to
  # and including this lesson, with a line under it that names the smaller number: what is done at
  # the start, what is left near the end. The last lesson should feel like a finish line.
  #
  #   "First lesson of Marcus's 10-hour package"
  #   "After this lesson: 3 of 10 hours done"
  #   "Halfway through Marcus's package after this lesson"
  #   "3 hours left after this lesson"
  #   "Last lesson of Marcus's 10-hour package"
  #
  # With 2 hours or less left after the lesson, no other package credit waiting and no package that renews by itself,
  # the card adds "A good time to offer Marcus the next package" and who to send it to. A "Paid per lesson"
  # package also says what the lesson puts in the wallet, "S$95.85 to your wallet"; a "Paid upfront"
  # one says "Paid upfront". The lesson that finishes a package says "Finishing this package unlocks
  # Paid upfront" to a coach who can't offer that yet. Credit that came from no package (given back
  # for weather, or waived) says "Paid with 1 h of credit". When a card pays for the rest, both say so:
  # "Paid with 30 min of credit, then by card". A lesson link holds no credit until the
  # student confirms it, so it says what it would use then: "Uses 1 h of credit once Priya confirms".
  #
  # While the payer's bank has the package's payment (Packages::Chargeback) the rest of the package can't be booked, so the
  # card has no bar and no offer: "Paid with 1 h of credit. Sarah's bank took back the payment for the package."
  #
  # Shown for the same lessons as the card's money line (LessonMoney): still to be taught or
  # answered. Credit for money taken early (Payments::TakenEarly) is from no package either, and says what
  # the lesson puts in the wallet all the same. The package is named after whoever paid for it: "Lisa's" for Chloe's lesson.
  #
  # A package is credit HiCoach has the purchase of (credit_batches.package_purchase_id). The sample
  # data's credit, written with no purchase, reads as credit from no package. A package bought on a
  # site with payments off shows its progress with no wallet line: nothing was paid.
  #
  # "Done" is the credit of the package that lessons have used, plus what the lessons before this
  # one hold, plus what this lesson holds. Credit is taken from the batch that expires soonest, so
  # a lesson that finishes one package and starts the next shows the one it finishes.
  class LessonCredit
    STATUSES = LessonMoney::STATUSES
    OFFER_WITHIN_MINUTES = 120

    Row = Struct.new(:batch_id, :lesson_id, :minutes, :status, :starts_at)

    # { lesson id => what its card says }, for the lessons that credit pays for; a lesson with no
    # credit has no entry. The whole list is read in a fixed number of queries.
    def self.for(lessons, now: Time.current)
      new(lessons, now: now).call
    end

    def initialize(lessons, now:)
      @lessons = lessons.select { STATUSES.include?(_1.status) && _1.reserved_credit_minutes.positive? }
      @links = lessons.select { _1.status == "waiting_for_student" && _1.payer }
      @now = now
    end

    def call
      @lessons.to_h { [ _1.id, entry(_1) ] }.merge(waiting)
    end

    private

    def entry(lesson)
      use = package_uses(lesson).find { _1.credit_batch.from_package? }
      unless use
        cents = wallet_cents(lesson)
        return plain(paid_with(lesson)).merge(wallet_cents: cents, wallet_line: wallet_line(lesson, cents))
      end

      batch = use.credit_batch
      ahead = ahead_of(lesson, batch)
      done = [ ahead + use.minutes, batch.minutes ].min
      left = batch.minutes - done
      name = payer_first_name(lesson)
      by_bank = Credits.taken_by_bank?(use)
      offer = !by_bank && left <= OFFER_WITHIN_MINUTES && !more_waiting?(lesson, batch) && !renews?(lesson)
      cents = wallet_cents(lesson)
      { line: by_bank ? "#{paid_with(lesson)}. #{name}'s bank took back the payment for the package." : line(name, batch.minutes, ahead, done),
        done_minutes: (done unless by_bank), total_minutes: (batch.minutes unless by_bank),
        part_line: (paid_with(lesson) if by_card(lesson) && !by_bank),
        wallet_cents: cents, wallet_line: wallet_line(lesson, cents),
        offer_line: ("A good time to offer #{name} the next package" if offer),
        unlock_line: ("Finishing this package unlocks Paid upfront" if left.zero? && !upfront_allowed?(lesson.coach_profile)),
        offer: ({ learner_id: lesson.learner_id, payer_id: lesson.payer_id } if offer) }
    end

    # shortcut: reads each payer's credit on its own, fine for a page of 20 lessons or a week; read them together
    # if a list ever shows more.
    def waiting
      @links.each_with_object({}) do |lesson, found|
        minutes = Lessons::Payment.new(lesson, now: @now, confirming: lesson.payer).credit_minutes
        found[lesson.id] = plain("Uses #{Copy.credits(minutes)} once #{payer_first_name(lesson)} confirms") if minutes.positive?
      end
    end

    # "Paid with 1 h of credit", or both parts when a card pays too: "Paid with 30 min of credit, then by card".
    def paid_with(lesson) = "Paid with #{Copy.credits(lesson.reserved_credit_minutes)}#{by_card(lesson)}"

    # In the words of New lesson (Lessons::BookConfirmed); nil when a card pays nothing. The card's amount is on the
    # lesson's own page only (Joshua, 9 Dec 2026).
    def by_card(lesson)
      return unless Lessons::Payment.new(lesson, now: @now).card_cents.positive?

      lesson.reserved_credit_minutes < lesson.duration_minutes ? ", then by card" : ", and the distance charge by card"
    end

    # Credit with no package to show the progress of.
    def plain(line)
      { line: line, done_minutes: nil, total_minutes: nil, part_line: nil,
        wallet_cents: 0, wallet_line: nil, offer_line: nil, unlock_line: nil, offer: nil }
    end

    def line(name, total, ahead, done)
      hours = total / 60
      if done == total then "Last lesson of #{name}'s #{hours}-hour package"
      elsif ahead.zero? then "First lesson of #{name}'s #{hours}-hour package"
      elsif done * 2 == total then "Halfway through #{name}'s package after this lesson"
      elsif done * 2 < total then "After this lesson: #{amount(done)} of #{hours} hours done"
      else "#{amount(total - done, unit: true)} left after this lesson"
      end
    end

    # 180 -> "3" (or "3 hours"), 60 -> "1" ("1 hour"), 90 -> "1 h 30 min".
    def amount(minutes, unit: false)
      return Copy.duration(minutes) unless (minutes % 60).zero?

      hours = minutes / 60
      unit ? "#{hours} #{hours == 1 ? 'hour' : 'hours'}" : hours.to_s
    end

    # The lesson's uses of credit that pays the coach as it is used, or did when it was bought, the batch that expires soonest first.
    def package_uses(lesson)
      (uses[lesson.id] || []).select { _1.credit_batch.package_purchase_id }
                             .sort_by { [ _1.credit_batch.expires_on, _1.credit_batch.added_at, _1.credit_batch_id ] }
    end

    # The batch's credit that is done before this lesson: what other lessons have used, and what
    # lessons before this one hold.
    def ahead_of(lesson, batch)
      (rows[batch.id] || []).sum do |row|
        next 0 if row.lesson_id == lesson.id

        row.status == "used" || before?(row, lesson) ? row.minutes : 0
      end
    end

    def before?(row, lesson)
      ([ row.starts_at, row.lesson_id ] <=> [ lesson.starts_at, lesson.id ]).negative?
    end

    # What the lesson puts in the wallet when it ends: each "Paid per lesson" package's share for
    # the credit the lesson holds, worked out as Packages::Earn will (the cents the rounding leaves
    # go with the last of the credit).
    def wallet_cents(lesson) = package_uses(lesson).sum { hicoach_adds(lesson, _1) } + credit_cents(lesson)

    # HiCoach's part for its own promo code, which made the money this credit was smaller (PromoCodes::HicoachPays.for_credit).
    def hicoach_adds(lesson, use)
      purchase = use.credit_batch.package_purchase
      return 0 unless purchase.hicoach_adds_cents.positive? && purchase.card_payment.lesson_id != lesson.id

      others = (rows[use.credit_batch_id] || []).reject { [ lesson.id, purchase.card_payment.lesson_id ].include?(_1.lesson_id) }
      before = others.select { _1.status == "used" || before?(_1, lesson) }.sum(&:minutes)
      ::PromoCodes::HicoachPays.credit_share(purchase, before + use.minutes) - ::PromoCodes::HicoachPays.credit_share(purchase, before)
    end

    def credit_cents(lesson)
      package_uses(lesson).sum do |use|
        purchase = use.credit_batch.package_purchase
        next 0 if purchase.upfront? || purchase.settled? || !purchase.paid?

        unpaid = use.minutes - paid_already(lesson, use)
        next 0 if unpaid.zero?

        still_to_pay = unpaid_before(lesson, use)
        # Credit taken for a dispute, or paid back as a coach is removed, brings nothing more.
        done = purchase.earned_minutes + use.credit_batch.paid_back_minutes
        next purchase.hour_cents * unpaid / 60 if done + still_to_pay.sum + unpaid < purchase.minutes

        [ purchase.coach_cents - purchase.paid_out_cents - purchase.paid_back_cents - still_to_pay.sum { purchase.hour_cents * _1 / 60 }, 0 ].max
      end
    end

    # The minutes each lesson before this one will still bring, the soonest first.
    def unpaid_before(lesson, use)
      paid = paid_as_expired(use)
      booked_before(lesson, use).sort_by { [ _1.starts_at, _1.lesson_id ] }.map do |row|
        covered = [ row.minutes, paid ].min
        paid -= covered
        row.minutes - covered
      end
    end

    # The other lessons before this one that hold credit of the batch.
    def booked_before(lesson, use)
      (rows[use.credit_batch_id] || []).select { _1.lesson_id != lesson.id && _1.status == "reserved" && before?(_1, lesson) }
    end

    # The batch's minutes that booked lessons hold and the coach was paid for as expired while a holiday had cancelled one
    # of them. The first to be taught brings nothing more (Packages::Earn.paid_as_expired).
    def paid_as_expired(use)
      taken = (rows[use.credit_batch_id] || []).sum(&:minutes) + use.credit_batch.paid_back_minutes
      [ use.credit_batch.package_purchase.expired_minutes - [ use.credit_batch.minutes - taken, 0 ].max, 0 ].max
    end

    def paid_already(lesson, use)
      (paid_as_expired(use) - booked_before(lesson, use).sum(&:minutes)).clamp(0, use.minutes)
    end

    def wallet_line(lesson, cents)
      return "#{Copy.money(cents)} to your wallet" if cents.positive?
      return "Paid upfront" if package_uses(lesson).any? { _1.credit_batch.package_purchase.upfront? }

      paid = package_uses(lesson).find { paid_already(lesson, _1).positive? } or return
      on = CoachEarning.where(package_purchase_id: paid.credit_batch.package_purchase_id, source: "package_credit_expired").maximum(:earned_at)
      "Paid to your wallet on #{Copy.day(on)}" if on
    end

    # Whether the payer has other package credit to book with once this batch is finished: then
    # they have the next package already.
    def more_waiting?(lesson, batch)
      open_batches.any? do |other|
        other.id != batch.id && other.payer_id == lesson.payer_id && other.coach_profile_id == lesson.coach_profile_id &&
          other.sport_id == lesson.sport_id && other.left_minutes.positive?
      end
    end

    # Whether a package of the payer's in that sport buys the next one by itself once its credit is used up. The coach
    # isn't told that it does: the offer is only left out.
    def renews?(lesson)
      @renews ||= {}
      whose = [ lesson.payer_id, lesson.coach_profile_id, lesson.sport_id ]
      @renews.fetch(whose) { @renews[whose] = !::Packages::Renew.next_cents(packages.fetch(whose, []), now: @now).nil? }
    end

    # Every package the lessons' payers bought from their coach, by payer, coach and sport.
    def packages
      @packages ||= CreditBatch.where(payer_id: @lessons.map(&:payer_id).uniq, coach_profile_id: @lessons.map(&:coach_profile_id).uniq)
                               .where.not(package_purchase_id: nil).includes(package_purchase: [ :package, :payer, :card_disputes ])
                               .group_by { [ _1.payer_id, _1.coach_profile_id, _1.sport_id ] }
    end

    def payer_first_name(lesson)
      lesson.payer ? Copy.first_name(lesson.payer.name) : "the student"
    end

    def upfront_allowed?(coach)
      @upfront_allowed ||= {}
      @upfront_allowed.fetch(coach.id) { @upfront_allowed[coach.id] = Packages.upfront_allowed?(coach) }
    end

    # The lessons' credit, by lesson.
    def uses
      @uses ||= CreditUse.where(lesson_id: @lessons.map(&:id)).where.not(status: "returned")
                         .includes(credit_batch: { package_purchase: :card_disputes }).group_by(&:lesson_id)
    end

    def package_batch_ids
      @package_batch_ids ||= uses.values.flatten.map(&:credit_batch).select(&:package_purchase_id).map(&:id).uniq
    end

    # Everything lessons take from those packages, by batch.
    def rows
      @rows ||= CreditUse.where(credit_batch_id: package_batch_ids).where.not(status: "returned").joins(:lesson)
                         .pluck(:credit_batch_id, :lesson_id, :minutes, :status, "lessons.starts_at")
                         .map { Row.new(*_1) }.group_by(&:batch_id)
    end

    # The package credit the lessons' payers can still book with.
    def open_batches
      @open_batches ||= CreditBatch.where(payer_id: @lessons.map(&:payer_id).uniq, coach_profile_id: @lessons.map(&:coach_profile_id).uniq)
                                   .where.not(package_purchase_id: nil).bookable(Credits.today(@now)).not_used_up
                                   .includes(:credit_uses).select(&:from_package?)
    end
  end
end
