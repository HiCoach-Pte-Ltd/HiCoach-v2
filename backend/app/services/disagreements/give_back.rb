module Disagreements
  # HiCoach decides for the student (spec, "Weather reports, coach no-show and contests", Joshua,
  # 11 Dec 2026): all of a lesson goes back, or part of it in 5-minute steps.
  #
  # - What the card paid goes back to the card, and the same amount comes off the coach's wallet:
  #   the coach bears the fee on the payment. The distance charge goes back only with the whole lesson.
  # - What credit paid comes back as new credit with the coach, lasting as long as any credit given
  #   back (Credits::Settle). The coach keeps what the first credit paid them, and the new credit
  #   pays nothing more, so nothing comes off the wallet.
  # - With a coach whose account is switched off or closed nobody can use that credit, so what was bought goes back as
  #   money (M175): what the coach got for it, as when a coach is removed (Packages::PayBack), to the card the package
  #   was paid with, and off the wallet. HiCoach's fee isn't returned. Credit nobody paid for has no price, and stays credit.
  # - In a lesson paid with both, the card's part goes back first.
  # - Credit given back for the lesson before (by the coach, or the rules for weather) is taken back:
  #   the minutes picked are the total. What the student has already used or booked with comes off
  #   what goes back instead. With all of the lesson used that way, the distance charge can still go back (M231).
  # - A lesson still unpaid isn't owed any more; only all of it can be let go. What the student has used of the credit
  #   given back stays owed: they had that much of the lesson (M232).
  # - HiCoach paid the coach for all that was owed and the card then paid only a part (Payments::Unpaid.cover): with the
  #   whole lesson, the rest of what HiCoach paid comes off the wallet too, so the coach keeps nothing of it (M255).
  class GiveBack
    # card_cents: back to the card. owed_cents: not owed any more. still_owed_cents: what stays owed. credit_minutes: new credit.
    # coach_cents: off the coach's wallet. by_hand_cents: what went back at Airwallex already and is part of it.
    # bought: [[ CreditBatch, cents ]], credit that goes back as money, to the payment of its package. cover_cents: of coach_cents,
    # what HiCoach had paid the coach above what the card paid since.
    Amounts = Data.define(:card_cents, :owed_cents, :credit_minutes, :coach_cents, :by_hand_cents, :still_owed_cents, :bought, :cover_cents) do
      def initialize(by_hand_cents: 0, still_owed_cents: 0, bought: [], cover_cents: 0, **rest) = super
      def bought_cents = bought.sum(&:last)
      def none? = card_cents.zero? && owed_cents.zero? && credit_minutes.zero? && by_hand_cents.zero? && bought.empty?
    end

    CHANGED = "This lesson's payment changed a moment ago. Look at it again, then decide.".freeze

    # What it reads of a lesson, for a list of lessons to load at once.
    READS = [ :payer, :unpaid_charge, :promo_code, { cancellation: :moves, credit_batches: :credit_uses,
                                                     card_payments: %i[card_refunds card_disputes left_over_payment] } ].freeze

    # For a lesson, or for a student's place in a group class. still_to_charge is a lesson's alone.
    def self.for(subject, now:, still_to_charge: nil, by_hand_cents: 0)
      return ClassGiveBack.new(subject, now: now, by_hand_cents: by_hand_cents) if subject.is_a?(GroupClassPlace)

      new(subject, now: now, still_to_charge: still_to_charge, by_hand_cents: by_hand_cents)
    end

    # hicoach_pays: after the time to disagree (LateGiveBack), for a lesson only. Only what the card paid goes back then, and
    # nothing comes off the coach. Credit given back would have the coach teach an hour for nothing.
    # by_hand_cents: what already went back at Airwallex without HiCoach (Payments::RefundedByHand). As with credit given
    # back before, the minutes picked are the total, so it comes off what is sent. Whether the coach bears it is for
    # staff to say (Decide), so it isn't in coach_cents.
    # still_to_charge: whether a card is about to pay for the lesson (still_to_charge?), when a list has asked for all of its lessons at once.
    def initialize(lesson, now:, hicoach_pays: false, still_to_charge: nil, by_hand_cents: 0)
      @by_hand_cents = by_hand_cents
      @lesson = lesson
      @now = now
      @hicoach_pays = hicoach_pays
      @still_to_charge = still_to_charge
      @payment = Lessons::Payment.new(lesson, now: now)
    end

    # Why nothing can be given back, for staff; nil when it can.
    def problem
      return @problem if defined?(@problem)

      @problem = if @hicoach_pays && (why = not_late) then why
      elsif charge_to_come?
        "This #{noun} isn't charged yet, so there is nothing to give back. Try again a few minutes after it ends."
      elsif !charged_for? && @lesson.try(:cancellation)&.in_old_app?
        "This lesson was cancelled in the old app, so nothing can go back from here. Look there for its payment."
      elsif !charged_for? && (early = Payments::TakenEarly.payment(@lesson))&.status == "credited"
        "#{Payments::TakenEarly.came_back_line(early, whose: "#{payer_name}'s")} So there is nothing to give back."
      elsif !charged_for? && (taken = CardPayment.for_nothing(@lesson))
        "This #{noun} costs nothing as it stands, so there is nothing to give back here. What becomes of the " \
          "#{Copy.money(taken.left_over_payment.amount_cents)} already taken from #{payer_name}'s card is on the #{noun}'s own page."
      elsif !charged_for? then "Nothing was charged for this #{noun}, so there is nothing to give back."
      elsif paid_outside?
        "#{payer_name} paid for this #{noun} outside the app, so it can't go back to a card. Give the money back yourself."
      elsif disputed?
        "#{payer_name} disputed this payment with the bank, so it can't go back to the card from here. See Disputes."
      elsif paid_in_old_app
        "#{payer_name} paid for this lesson in the old app, so nothing can go back from here. Give a card payment back in Stripe yourself."
      elsif paid_in_old_app == false then "This lesson wasn't paid for in the old app, so there is nothing to give back."
      elsif steps.empty? then "There is nothing left to give back for this #{noun}."
      end
    end

    # Each length that can go back, all of the lesson first: [ minutes, "1 h (all of it): S$80 to Lisa's card" ], or "the
    # distance charge: S$10 to Lisa's card" once only that is left.
    def choices
      return [] if problem

      steps.reverse.map do |minutes|
        what = distance_only?(minutes) ? "the distance charge" : "#{Copy.duration(minutes)}#{' (all of it)' if minutes == all_minutes}"
        [ minutes, "#{what}: #{say(amounts(minutes))}" ]
      end
    end

    # What already went back at Airwallex, for staff; nil with nothing.
    def by_hand_note
      "#{Copy.money(@by_hand_cents)} of this payment already went back at Airwallex. It counts, so only the rest is sent." if @by_hand_cents.positive?
    end

    # That the student's bank asks about the payment, so what goes back waits, for staff before they pick it; nil when it doesn't.
    def bank_note
      return if problem || !bank_asks?

      coach = Copy.first_name(@lesson.coach_profile.user.name)
      "#{payer_name}'s bank is asking about this payment and has taken nothing. What you give back comes off #{coach}'s wallet now. " \
        "It goes to #{payer_name}'s card once the bank has finished: send it from this page then. If the bank gives #{payer_name} the money, it isn't sent as well."
    end

    # That HiCoach paid the coach for a lesson still owed for, which comes off the wallet again when staff let it go, for
    # staff before they pick it; nil when it didn't. The same for what the card hasn't paid of it since.
    def cover_note
      return if problem || !unpaid&.covered?

      back = amounts(length)
      coach = Copy.first_name(@lesson.coach_profile.user.name)
      return part_cover_note(coach, back.cover_cents) unless owing

      paid = owing.fee.coach_receives_cents(owing.amount_cents)
      off = back.coach_cents - back.bought.sum(&:last)
      "HiCoach paid #{coach} #{Copy.money(paid)} for this #{noun}, because #{payer_name} hadn't paid. " \
        "If #{payer_name} no longer owes it, #{off == paid ? 'that' : "#{Copy.money(off)} of it"} comes off #{coach}'s wallet again."
    end

    # What happens to credit given back for the lesson before, for staff; nil with none.
    def credit_note
      given = given_batches.sum(&:minutes)
      return if given.zero?

      line = "#{payer_name} got #{Copy.credits(given)} back for this lesson already. Giving money or credit back here takes it back."
      already_used.zero? ? line : "#{line} #{Copy.duration(already_used)} of it is used or booked with, so that comes off what goes back."
    end

    # That credit given back can't be booked with, because the coach's account or the payer's is switched off or closed,
    # for staff before they pick it; nil when it can be, or when no credit would go back. Credit that goes back as
    # money for the coach's account is said too.
    def no_booking_note
      coach, payer = @lesson.coach_profile, @lesson.payer
      return if (Identity::Access.bookable?(coach) && !Identity::Access.refused?(payer)) || problem

      credit, bought = steps.map { amounts(_1) }.then { |all| [ all.any? { _1.credit_minutes.positive? }, all.any? { _1.bought.any? } ] }
      return (payer_shut_note(payer) if credit) if Identity::Access.bookable?(coach)
      return unless credit || bought

      name = Copy.first_name(coach.user.name)
      [ "#{name}'s account is #{Identity::Access.shut_how(coach.user)}, so #{payer_name} can't book with credit you give back here.",
        ("What a package paid for goes back as money instead: what #{name} got for it, without HiCoach's fee. It comes off #{name}'s wallet." if bought),
        ("Credit nobody paid for still comes back as credit, and is listed on #{name}'s page, under \"Credit that is not paid back\", to settle by hand." if credit && bought),
        ("It is listed on #{name}'s page, under \"Credit that is not paid back\", to settle by hand." if credit && !bought) ].compact.join(" ")
    end

    # Records what goes back on the disagreement and moves it. Call it inside CoachLock, with the
    # disagreement locked. Raises Admin::Refused; Payments::Unavailable when a hold still open on an
    # unpaid lesson can't be let go.
    def call(disagreement, minutes, by:)
      lock_credit
      raise Admin::Refused, problem if problem
      raise Admin::Refused.new("Pick how much of the #{noun} goes back.", field: :choice) unless steps.include?(minutes)

      back = amounts(minutes)
      disagreement.update!(refunded_minutes: minutes, refunded_cents: back.card_cents + back.bought_cents, refunded_credit_minutes: back.credit_minutes,
                           credit_taken_back_minutes: given_batches.sum(&:minutes) - already_used)
      settle_credit
      send_to_card(back.card_cents) if back.card_cents.positive?
      back.bought.each { |batch, cents| Packages::Kept.purchase(batch).card_refunds.create!(amount_cents: cents, disagreement: disagreement) }
      let_go_of_what_is_owed(by, minutes, back) if back.owed_cents.positive?
      # Each part its own row: the income statement reads what a row was for.
      [ back.coach_cents - back.bought_cents - back.cover_cents, back.cover_cents ].each { self.class.take_off_wallet(@lesson, _1, now: @now) if _1.positive? }
      back.bought.each { |batch, cents| self.class.take_off_wallet(@lesson, cents, batch: batch, now: @now) }
    end

    # What goes back to the student comes off the coach's wallet. Call it inside CoachLock.
    # batch: the credit it was the money of. "Paid upfront", or as expired for an hour that came back (Packages::Kept), the coach
    # has that money already, so it counts at once and makes a withdrawal not yet sent smaller, as in Packages::PayBack. All else counts
    # when the lesson's own pay does.
    def self.take_off_wallet(lesson, cents, now:, batch: nil)
      coach = lesson.coach_profile
      purchase = Packages::Kept.purchase(batch) if batch
      (purchase&.upfront? || batch&.kept_from ? CoachEarning : CoachEarning.about(lesson))
        .create!(coach_profile: coach, package_purchase: purchase, source: "refund", amount_cents: -cents, earned_at: now)
      Payments::Chargeback.recover(coach, now)
    end

    # What a package's credit comes back as in money, were all of the lesson given back. The page sends it along, so that
    # a decision made on an old page is refused (Decide).
    def bought_cents = problem ? 0 : amounts(length).bought_cents

    private

    def part_cover_note(coach, cents)
      return unless cents.positive?

      "HiCoach paid #{coach} #{Copy.money(covered_cents)} for this #{noun} while #{payer_name} still owed it, and #{payer_name}'s card has paid " \
        "#{Copy.money(charged.earned_from_cents)} since. If all of the #{noun} goes back, the other #{Copy.money(cents)} comes off #{coach}'s wallet too."
    end

    def noun = "lesson"

    # A closed account's credit is on the Payouts page (Student::CloseAccount.for_staff).
    def payer_shut_note(payer)
      then_what = Identity::Access.closed?(payer) ? ". The Payouts page lists it, to settle by hand." : " until the account is on again."
      "#{payer_name}'s account is #{Identity::Access.shut_how(payer)}, so credit you give back here can't be booked with#{then_what}"
    end

    def length = @lesson.duration_minutes
    def by_card = length - credit_paid_minutes
    # The most that can go back.
    def all_minutes = @hicoach_pays ? by_card : length

    def not_late
      if @lesson.disagreement then "This lesson was decided on the Disagreements page already."
      elsif @now < Disagreements.until(@lesson)
        "The student and the coach can still press Report, until #{Copy.day_time(Disagreements.until(@lesson))}. Decide it on the Disagreements page then."
      elsif charged.nil? then "No card was charged for this lesson, so there is no money to give back."
      # All of the credit given back is taken when money goes back, so the part they paid with credit would be lost.
      elsif credit_paid_minutes.positive? && given_batches.any?
        "#{payer_name} paid part of this lesson with credit and got credit back for it already, so nothing more goes back from here."
      end
    end

    def payer_name = @payment.payer_first_name
    def charged = @charged ||= @lesson.card_payments.find { _1.status == "charged" }
    def unpaid = @lesson.unpaid_charge
    def owing = (unpaid unless unpaid.nil? || unpaid.paid?)
    def paid_outside? = UnpaidCharge::PAID_TO.include?(unpaid&.paid_to)
    def disputed? = charged.present? && charged.card_disputes.any? { bank_or_refunded?(_1) }
    # Money given back for the bank's enquiry (Payments::Chargeback) can't go back a second time from here. While the bank only
    # asks, staff can decide (Joshua, M157): the coach pays now, and the refund waits (Payments::Chargeback.why_no_refund). Not
    # for money HiCoach gives back late: he wasn't asked about that.
    def bank_or_refunded?(dispute) = dispute.money_taken? || dispute.refunded_cents.positive? || (@hicoach_pays && !dispute.over?)
    def bank_asks? = charged.present? && charged.card_disputes.any? { !_1.over? }

    # What is charged for it hasn't been taken yet, but is about to be.
    def charge_to_come?
      @lesson.status == "confirmed" || (charged_for? && (@lesson.card_payments.any?(&:held?) || still_to_charge?))
    end

    def paid_in_old_app = @lesson.paid_in_old_app
    def credit_paid_minutes = @payment.credit_minutes
    def send_to_card(cents) = charged.card_refunds.create!(amount_cents: cents, by_hand_cents: @by_hand_cents)
    # A lesson being booked takes credit under the same lock.
    def lock_credit = CreditBatch.where(lesson_id: @lesson.id).lock.load
    def settle_credit = Credits::Settle.new(@lesson, now: @now, deciding: true).call
    # What the card paid for it, without what nobody earned: staff settle that by hand (LeftOverPayment).
    def paid_by_card_cents = charged&.earned_from_cents

    def charged_for?
      @lesson.payer_id.present? && !Cancellations::Rules.free?(@lesson) &&
        (@lesson.status == "completed" || (@lesson.status == "cancelled" && @lesson.cancellation&.charged?))
    end

    # A late cancellation the charging job hasn't reached, or couldn't finish: a card is about to pay for it.
    def still_to_charge?
      return false unless Payments.on? && @lesson.status == "cancelled"
      return @still_to_charge unless @still_to_charge.nil?

      Payments::Charge.still_to_charge(id: @lesson.id, now: @now).any?
    end

    def steps = @steps ||= (owing ? [ length ] : Waivers.steps(all_minutes)).reject { amounts(_1).none? }

    # Credit given back for the lesson before the decision, and how much of it lessons have taken.
    # Not the credit of an earlier payment for it (Payments::TakenEarly), which was no part of what is given back.
    def given_batches
      @given_batches ||= begin
        batches = @lesson.credit_batches
        batches = CreditBatch.where(lesson_id: @lesson.id).includes(:credit_uses) unless batches.loaded?
        batches.reject { _1.source == Payments::TakenEarly::SOURCE }
      end
    end
    def already_used = given_batches.sum(&:taken_minutes)

    def amounts(minutes)
      back = [ minutes - already_used, 0 ].max
      from_card = [ back, by_card ].min
      credit = [ back - from_card, credit_paid_minutes ].min
      return Amounts.new(card_cents: 0, owed_cents: 0, credit_minutes: 0, coach_cents: 0) if back.zero? && !distance_only?(minutes)
      if owing
        off = already_used.zero? ? owing.amount_cents : card_cents(from_card, whole: true)
        # A card can't pay less than the lowest payment, so no less than that stays owed.
        left = owing.fee.charge_cents(owing.amount_cents - off).clamp(0, owing.amount_cents)
        covered = owing.covered? ? owing.fee.coach_receives_cents(owing.amount_cents) - owing.fee.coach_receives_cents(left) : 0
        return as_money(Amounts.new(card_cents: 0, owed_cents: owing.amount_cents - left, credit_minutes: credit, coach_cents: covered, still_owed_cents: left))
      end

      cents = paid_by_card_cents ? card_cents(from_card, whole: minutes == all_minutes) : 0
      # Fewer minutes than what went back by hand was for aren't offered: that can't be undone.
      by_hand = cents >= @by_hand_cents ? @by_hand_cents : 0
      cents = [ cents - @by_hand_cents, 0 ].max
      cover = minutes == length ? cover_left_cents : 0
      as_money(Amounts.new(card_cents: cents, owed_cents: 0, credit_minutes: credit, coach_cents: @hicoach_pays ? 0 : cents + cover, by_hand_cents: by_hand, cover_cents: cover))
    end

    # What HiCoach paid the coach while it was owed.
    def covered_cents = unpaid&.covered? ? unpaid.fee.coach_receives_cents(unpaid.amount_cents) : 0

    # What the coach would keep of it when all that the card paid since comes off. Not when HiCoach pays what goes back, nor
    # once the student has used credit given back for the lesson: not all of it goes back then.
    def cover_left_cents
      return 0 if @hicoach_pays || charged.nil? || already_used.positive?

      [ covered_cents - charged.earned_from_cents, 0 ].max
    end

    # The same, with the credit that was bought as money when nobody can book the coach any more.
    def as_money(back)
      left = back.credit_minutes
      return back if left.zero? || Identity::Access.bookable?(@lesson.coach_profile)

      bought = bought_uses.filter_map do |use, worth|
        minutes = [ left, use.minutes ].min
        left -= minutes
        cents = worth * minutes / use.minutes
        [ use.credit_batch, cents ] if cents.positive?
      end
      back.with(credit_minutes: left, bought: bought, coach_cents: back.coach_cents + bought.sum(&:last))
    end

    # The lesson's credit that money can go back for, and what the coach got for it: [[ CreditUse, cents ]]. Not while
    # the package's payment is disputed, or was taken back: then it comes back as credit, which staff settle by hand.
    def bought_uses
      @bought_uses ||= CreditUse.where(lesson_id: @lesson.id, status: "used").includes(credit_batch: { package_purchase: :card_disputes, kept_from: :card_disputes })
                                .order(:created_at, :id).filter_map do |use|
        batch = use.credit_batch
        purchase = Packages::Kept.purchase(batch)
        next unless purchase&.paid? && purchase.intent_id.present? &&
                    Payments::Chargeback.why_no_refund(CardRefund.new(package_purchase: purchase, amount_cents: 1)).nil?

        # More than the hour's value for a package's last credit, which has the cents the rounding leaves.
        got = batch.kept_from ? 0 : purchase.coach_earnings.where(lesson_id: @lesson.id, source: "package_credit_used").sum(:amount_cents)
        worth = [ got, purchase.hour_cents * use.minutes / 60 ].max
        [ use, worth ] if worth.positive?
      end
    end

    # The student has had all of the lesson back as credit and used it, so only the distance charge is left.
    def distance_only?(minutes) = minutes == length && already_used >= length

    # What the card paid for the lesson, or is still to pay for it.
    def paid_or_owed_cents = owing ? owing.amount_cents : charged.earned_from_cents

    # The price of those minutes, never more than was charged. With the whole lesson, also what was
    # charged on top of its price: the distance charge. Never what nobody earned of it, which staff settle (LeftOverPayment).
    def card_cents(minutes, whole:)
      # A promo code came off the card's part: each minute carries its share of what the code took off.
      off = @payment.promo_off_cents
      price = ->(part) { Lesson.price_cents_for(@lesson.rate_cents, part) - (by_card.positive? ? off * part / by_card : 0) }
      cents = price[minutes]
      on_top = paid_or_owed_cents - price[by_card]
      on_top = [ on_top, @payment.surcharge_cents ].min if distance_only?(length)
      cents += on_top if whole
      cents.clamp(0, paid_or_owed_cents)
    end

    # "S$40 to Lisa's card and 30 min of credit"
    def say(back)
      return "nothing more to send, #{Copy.money(back.by_hand_cents)} went back already" if back.with(by_hand_cents: 0).none?

      [ ("#{Copy.money(back.card_cents)} to #{payer_name}'s card" if back.card_cents.positive?),
        *back.bought.map { |batch, cents| "#{Copy.money(cents)} to #{payer_name}'s #{Packages::Kept.purchase(batch).paynow? ? 'bank account' : 'card'} for the credit used" },
        ("#{payer_name} no longer owes #{Copy.money(back.owed_cents)}#{" and still owes #{Copy.money(back.still_owed_cents)}" if back.still_owed_cents.positive?}" if back.owed_cents.positive?),
        ("#{Copy.credits(back.credit_minutes)} for #{payer_name}" if back.credit_minutes.positive?) ].compact.join(", and ")
    end

    # A hold or bank approval still open is let go first, so the card isn't charged after all. What is
    # owed is then read again under its lock: a card payment begun since (Payments::Unpaid.card_paying?), or
    # anything else that changes what goes back (paid, covered by HiCoach, part paid with credit), refuses,
    # and nothing of the decision is kept. Money the student disputes with their bank stays on staff's list (LeftOverPayment).
    def let_go_of_what_is_owed(by, minutes, back)
      @lesson.card_payments.open.find_each { Payments::ReleaseHold.new(_1, now: @now, set_aside: true).call }
      unpaid.with_lock do
        fresh = amounts(minutes)
        still = [ fresh.owed_cents, fresh.coach_cents ] == [ back.owed_cents, back.coach_cents ]
        raise Admin::Refused, CHANGED.sub("lesson", noun) unless still && !Payments::Unpaid.card_paying?(unpaid)

        next unpaid.update!(paid_at: @now, paid_to: UnpaidCharge::NOBODY, marked_paid_by: by) if back.still_owed_cents.zero?

        unpaid.update!(amount_cents: back.still_owed_cents)
        # Whatever takes the money reads it from the lesson (Lessons::Payment#card_cents).
        @lesson.update_columns(let_go_cents: back.owed_cents)
      end
    end
  end
end
