module Lessons
  # How a lesson is paid: the credit reserved for it (lessons.reserved_credit_minutes, which
  # Credits::Settle keeps equal to what the lesson takes from the payer's credit), then the card for
  # the rest of the price. While payments are on, the hold is the real one (a CardPayment that is
  # held); while they are off it is a projection from the 6-day rule (spec, "Charging and credits").
  class Payment
    HOLD_DAYS_BEFORE = 6

    attr_reader :lesson

    # For the student, how lessons still to come are paid: "Your 1 h of credit pays for it.", "S$80 is charged to your card
    # when it ends.", or both for a part each. With no card saved: "S$80 is to be paid by card. You have
    # no card saved: add one in Account, Your card." Nil when nothing is to pay, or the old app took the money.
    def self.paid_with_line(lessons, now:)
      early, open = lessons.partition { Payments::TakenEarly.paid_line(_1) }
      payments = open.map { new(_1, now: now) }
      credit = payments.sum(&:credit_minutes)
      card = Payments.on? ? payments.sum(&:card_cents) : 0
      them, ends = lessons.one? ? [ "it", "when it ends" ] : [ "them", "as they end" ]
      used = "Your #{Copy.credits(credit)} pays for #{'part of ' if credit < lessons.sum(&:duration_minutes)}#{them}" if credit.positive?
      no_card = payments.any? { _1.card_cents.positive? && _1.no_card? }
      charged = "#{Copy.money(card)} is #{no_card ? 'to be paid by card' : "charged to your card #{ends}"}" if card.positive?
      line = [ used, charged ].compact.join(", and ").presence
      [ *early.map { Payments::TakenEarly.paid_line(_1) }, ("#{line}." if line),
        ("You have no card saved: add one in Account, Your card." if no_card) ].compact.join(" ").presence
    end

    # confirming: the login about to confirm a lesson link. The link reserves credit when it is
    # confirmed, so until then the credit that login has with the coach counts as what it would use.
    # The coach's screens pass the lesson's payer, so they say what the student's own page says.
    # credit: the minutes of credit to count, in place of what the lesson has (Payments::TakenEarly).
    # early: of that credit, the parts the payer's card paid before, in place of those on record (early, below).
    def initialize(lesson, now:, confirming: nil, credit: nil, early: nil)
      @lesson = lesson
      @now = now
      @confirming = confirming
      @credit = credit
      @early = early
    end

    # Credit used for the lesson, in minutes (60 = 1 credit); never more than the lesson's length.
    def credit_minutes
      @credit || [ lesson.reserved_credit_minutes + credit_on_confirming, lesson.duration_minutes ].min
    end

    # What becomes of that credit if the lesson is cancelled free: some of it can have passed its last day. Kept once
    # read, so a line written after the lesson is cancelled says the same.
    def freed = @freed ||= Credits.freed_by_cancelling(lesson, now: @now)
    def back_minutes = freed.back.minutes
    def expired_minutes = freed.expired_minutes

    # What the card would be charged: the price of the minutes credits don't cover and the distance
    # charge, raised to the lowest card payment of the lesson's own fee; 0 when credits cover the whole
    # lesson and it has no distance charge.
    # For a booking that asks for a group class, the most a place in it can cost, as for a place in any
    # class (GroupClasses::Price); credit doesn't pay for classes.
    # 0 for a lesson the old app took the money for: it is never paid for twice.
    # Less what HiCoach let go of an unpaid lesson (Disagreements::GiveBack).
    def card_cents
      return 0 if lesson.paid_in_old_app
      return GroupClasses::Price.most_cents(lesson) if lesson.for_class?

      [ fee.charge_cents(card_lesson_cents + surcharge_cents) - lesson.let_go_cents, 0 ].max
    end

    # A free lesson, or one a promo code pays for in full: no card and no credit is used for it.
    def nothing_to_pay? = credit_minutes.zero? && card_cents.zero?

    # The card pays more than its part of the lesson costs, because that part is under the lowest card
    # payment: whoever pays is told why (Copy.least_payment).
    def raised? = !lesson.for_class? && card_cents > card_lesson_cents + surcharge_cents

    # HiCoach's fee on the lesson's money: the one in force when the lesson was made (HasFee), whenever
    # the card is held or charged.
    def fee = lesson.fee

    # The distance charge the card pays, whatever credit covers (spec, "Distance surcharges": always
    # paid by card). A cancelled lesson had no trip, so it pays the charge only when the coach chose,
    # at booking, to still charge it then.
    def surcharge_cents
      lesson.status == "cancelled" ? no_trip_surcharge_cents : trip_cents
    end

    # The distance that charge starts at ("5 km or more").
    def surcharge_km = agreed ? agreed.agreed_surcharge_km : lesson.surcharge_km

    # The payment of whoever is confirming that keeps the charge of an earlier place, or nil (Payments::TakenEarly.agreed).
    def agreed
      return @agreed if defined?(@agreed)

      @agreed = Payments::TakenEarly.agreed(@confirming, lesson)
    end

    # What a cancellation that is charged takes from the card (weather, or the student cancelling
    # late), for a lesson that isn't cancelled yet: no trip happens.
    def no_trip_card_cents
      return 0 if lesson.paid_in_old_app

      fee.charge_cents(card_lesson_cents + no_trip_surcharge_cents)
    end

    # The code that leaves a late cancellation nothing to take, or nil: then nobody is told it is charged.
    def late_free_code = (promo_code&.code if credit_minutes.zero? && no_trip_card_cents.zero?)

    # The price of the minutes credits don't cover, before any promo code.
    def lesson_part_cents = Lesson.price_cents_for(lesson.rate_cents, lesson.duration_minutes - credit_minutes)

    # The lesson's promo code. A booking that asks for a group class never has one (rule 5).
    def promo_code = lesson.for_class? ? nil : lesson.promo_code

    # What the code takes off (spec, "Promo codes", rules 2 and 3): off the lesson's price only, never the
    # distance charge, and only off the part a card pays, so nothing when credit covers the lesson. Once for the
    # lesson: when part of it was paid by card before (taken_early), the code comes off both parts together, less
    # what it took off then.
    def promo_off_cents
      off = PromoCodes::Price.off_cents(promo_code, lesson_part_cents + taken_early.sum(&:price), most: lesson.promo_most_cents)
      (off - taken_early.sum(&:off)).clamp(0, lesson_part_cents)
    end

    # The same with what it took off the part the card paid before: for whoever reads what the code took off the lesson.
    def promo_off_in_all_cents = promo_off_cents + taken_early.sum(&:off)

    # What the card pays for the lesson itself, after the code.
    def card_lesson_cents = lesson_part_cents - promo_off_cents

    # The minutes of the lesson that the card pays: none when a promo code takes off all that credit leaves.
    def card_minutes = card_lesson_cents.positive? ? lesson.duration_minutes - credit_minutes : 0

    # What HiCoach pays the coach for a lesson with one of HiCoach's own codes (rules 8, 10 and 17): what
    # the card's part before the code would bring the coach after the fee, less what it brings after the
    # code. 0 with no code, or with one of the coach's own. no_trip: for a cancellation that is charged.
    # The same for a part the card paid before (taken_early), whose own payment brings the coach what it did after the code.
    def hicoach_pays_cents(no_trip: false)
      return 0 unless promo_code&.hicoach?

      hicoach_pays_with(no_trip ? no_trip_surcharge_cents : surcharge_cents)
    end

    # What the coach gets for the card's part and from HiCoach when the lesson goes ahead with its trip, also for one
    # called off since (Coach::LessonWorth).
    def coach_receives_cents
      fee.coach_receives_cents(card_lesson_cents + lesson.surcharge_cents) + (promo_code&.hicoach? ? hicoach_pays_with(lesson.surcharge_cents) : 0)
    end

    # The card is held 6 days before a confirmed lesson (or at booking when closer than that); a lesson
    # link waiting for the student has no hold yet. Only meaningful for a lesson still to come.
    def hold_placed?
      return lesson.card_payments.any?(&:held?) if Payments.on?

      lesson.status == "confirmed" && card_cents.positive? && lesson.starts_at <= @now + HOLD_DAYS_BEFORE.days
    end

    # The card's part can only be owed as things stand: nothing is held and whoever pays has no card saved. Only a
    # lesson moved from the old app, or one staff made longer, gets this far without a card (Payments::CardGrace.paid_at_once?).
    def no_card?
      Payments.on? && lesson.payer.present? && !hold_placed? && Payments::PlaceHold.card_for(lesson.payer).nil?
    end

    # What a hold that is placed holds: its own amount while payments are on, which is more than the
    # card's part when the payer got credit after it was placed (CardHoldsJob keeps that hold).
    def held_cents
      (lesson.card_payments.find(&:held?)&.amount_cents if Payments.on?) || card_cents
    end

    # "Lisa"; "the student" for a lesson link no one has claimed yet.
    def payer_first_name
      lesson.payer ? Copy.first_name(lesson.payer.name) : "the student"
    end

    # The parts of the lesson its payer's card paid before the lesson came to cost more, which are credit used for it now
    # (Payments::TakenEarly.split): the minutes the lesson uses of it, and the cents that paid for how many. Of a lesson
    # that was called off, what it used until then, whatever has become of that credit since.
    Early = Data.define(:minutes, :cents, :paid_minutes) do
      def self.of(purchase, minutes) = new(minutes: minutes, cents: purchase.charged_cents, paid_minutes: purchase.minutes)
    end

    def early
      @early ||= Payments::TakenEarly.split_uses(lesson.id).includes(credit_batch: :package_purchase).order(:id)
                                     .map { Early.of(_1.credit_batch.package_purchase, _1.minutes) }
    end

    private

    # Each of those as the promo code counts it: its price before the code, and what was paid for it. Only read for a
    # lesson with a code. Never more than the credit counted here.
    EarlyPart = Data.define(:price, :paid) do
      def off = price - paid
    end

    def taken_early
      return [] unless promo_code && (@early || lesson.reserved_credit_minutes.positive?)

      @taken_early ||= begin
        left = credit_minutes
        early.map do |part|
          minutes = [ part.minutes, left ].min
          left -= minutes
          price = Lesson.price_cents_for(lesson.rate_cents, minutes)
          EarlyPart.new(price: price, paid: [ part.cents * minutes / part.paid_minutes, price ].min)
        end
      end
    end

    def hicoach_pays_with(trip)
      fee.coach_receives_cents(lesson_part_cents + trip) - fee.coach_receives_cents(card_lesson_cents + trip) +
        taken_early.sum { fee.coach_receives_cents(_1.price) - fee.coach_receives_cents(_1.paid) }
    end

    def credit_on_confirming
      return 0 unless @confirming && lesson.status == "waiting_for_student" && lesson.rate_cents.positive?

      @credit_on_confirming ||= Credits.balance(payer_id: @confirming.id, coach_profile_id: lesson.coach_profile_id,
                                                sport_id: lesson.sport_id, now: @now).minutes
    end

    def trip_cents = agreed ? agreed.agreed_surcharge_cents : lesson.surcharge_cents
    def no_trip_surcharge_cents = lesson.surcharge_when_no_trip ? trip_cents : 0
  end
end
