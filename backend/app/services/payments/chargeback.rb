module Payments
  # A student disputed a card charge with their bank (spec, "Chargebacks": "the coach pays", "the
  # amount is recovered from the coach's next payouts", and "Chargebacks in the app", 9 Dec 2026).
  #
  # Airwallex's message only names the dispute; what is true is asked of Airwallex, so a message
  # that comes twice, late or out of order does no harm. The dispute is recorded (CardDispute) and
  # the coach's wallet is made to match it:
  #
  # - While the bank has the money (CardDispute#money_taken?), the disputed amount is off the wallet:
  #   a CoachEarning below zero (chargeback), available at once. If that takes the wallet below
  #   zero, withdrawals asked for and not yet paid are reduced first, the latest first.
  # - Never more than was charged, with what came off the coach for a refund of the same payment: what the
  #   student gets twice is HiCoach's to bear (Joshua, 23 Dec 2026).
  # - What HiCoach still holds of a payment, that the lesson or class didn't cost, pays first (held_cents, M148). Staff give
  #   the student the rest of it and mark it as settled. When the bank's part comes back after that, it is on their list
  #   again, and they are told (CameBack).
  # - When the dispute is won or dropped, the amount goes back (chargeback_returned).
  #
  # A dispute of money that paid for nothing (CardPayment#paid_for_nothing?), such as S$80 taken for a place in a class where
  # it was only to be held, is recorded too, for staff to answer in time. Nobody earned that money, so no wallet moves.
  #
  # The coach is told each time money moves. A dispute of a payment HiCoach doesn't know is left
  # alone.
  #
  # A dispute of a package's payment is recorded in the same way, against its purchase. What it takes
  # is not the disputed amount but the package's unused credit and what that is worth to the coach, and
  # the student owes for the credit they used (Packages::Chargeback; Joshua, 21 Dec 2026).
  #
  # A dispute of the one payment that took a month of a weekly class (ClassMonth) is only recorded, for staff to settle
  # by hand (spec, "Monthly subscriptions"): how a month that is partly over is shared isn't decided (M123), so the dispute
  # moves no money. Until it is, the month runs on as if there were none: the coach is paid for each class to come, and
  # one they cancel is refunded (GroupClasses::Subscriptions) unless the bank has the payment (why_no_refund).
  class Chargeback
    def initialize(airwallex_id, now:)
      @airwallex_id = airwallex_id
      @now = now
    end

    # A wallet below zero is made up from withdrawals not yet paid, the latest first: one that is
    # used up is removed, or kept for staff once it was sent (Withdrawal, used_up), and its earnings can be
    # withdrawn again later. One whose transfer is with
    # Airwallex can't be changed any more; one whose transfer failed can (Payouts::Outcome asks for
    # this again when a transfer fails). Call it inside CoachLock.
    def self.recover(coach, now)
      short = -Coach::Wallet.available_cents(coach, now)
      coach.withdrawals.to_send.order(requested_at: :desc, id: :desc).each do |withdrawal|
        break unless short.positive?

        take = [ short, withdrawal.amount_cents ].min
        if take == withdrawal.amount_cents
          use_up(withdrawal)
        else
          withdrawal.update!(amount_cents: withdrawal.amount_cents - take, reduced_cents: withdrawal.reduced_cents + take)
        end
        short -= take
      end
    end

    # Why a refund (CardRefund) can't be sent to the card, for HiCoach's staff, or nil when it can: money the student's
    # bank has, or may still give back, would go back twice. Once a lesson's dispute is lost, a refund goes only when the
    # coach gave the bank's money back besides it; else what is left of it is settled by hand, as owed_note says.
    def self.why_no_refund(refund)
      paid = refund.paid
      name = Copy.first_name(paid.payer.name)
      sum = Copy.money(refund.amount_cents)
      open = paid.card_disputes.reject(&:over?)
      taken = paid.card_disputes.select(&:money_taken?)
      bank = "The bank gave #{name} #{Copy.money(taken.sum(&:amount_cents))} of this payment back"
      if open.any?
        # An old enquiry beside a dispute that is lost.
        return "#{bank}, and another enquiry about it is still open, so #{sum} can't be sent from here. Ask Airwallex whether the bank can " \
               "take more, then settle by hand what is still #{name}'s." if taken.any? && open.all?(&:may_never_end?)

        now = "#{name} disputed this payment with the bank, so #{sum} can't be sent now: the bank could give it back too. "
        return "#{now}Airwallex may never say how this one ends, so ask them. Once they say the bank won't take the money, " \
               "refund it in Airwallex's web app and mark it settled by hand." if open.all?(&:may_never_end?)

        return "#{now}Wait until the dispute is over. If it is won or dropped, send it then. If it is lost, this page says what to do."
      end

      # Accepting an enquiry (RFI) means that HiCoach refunds it there.
      if paid.card_disputes.any? { _1.stage == "RFI" && _1.status == "ACCEPTED" }
        return "HiCoach accepted the bank's enquiry about this payment at Airwallex, and its refund is made there, so #{sum} can't be sent from here: " \
               "#{name} could get it twice. Check in Airwallex's web app that #{name} got it, or refund it there. Then mark it settled by hand." if taken.empty?
        # Beside another dispute of the payment that the bank won.
        return "#{bank}, which is all of it, so the #{sum} isn't sent any more." if taken.sum(&:amount_cents) >= (refund.card_payment ? paid.charged_cents : paid.taken_cents)

        return "#{bank}, and HiCoach accepted an enquiry about it too, so #{sum} can't be sent from here. Check in Airwallex's web app what " \
               "#{name} got, then settle by hand what is still #{name}'s."
      end
      return if taken.empty?

      if refund.card_payment then covered = beyond_coach(paid)
      # All of it was the student's, so what the bank gave back is part of the refund.
      elsif taken.first.nothing_bought? then covered = taken.sum(&:amount_cents)
      else return "#{bank}, so #{sum} can't be sent from here. Settle by hand what is still #{name}'s."
      end
      return if covered.zero?

      left = refund.amount_cents - covered
      left.positive? ? "#{bank}. #{Copy.money(left)} of the #{sum} is still #{name}'s, so settle that by hand." : "#{bank}, so the #{sum} isn't sent any more."
    end

    # Whether staff can mark it settled by hand (SendRefund.by_hand!): not while a dispute that will end is open, when the
    # bank could still give the same money back.
    def self.can_settle?(refund) = refund.paid.card_disputes.all? { _1.over? || _1.may_never_end? }

    # What the bank gave back of a lesson's or place's payment that stands in for a refund of it that didn't go: it didn't
    # come off the coach for the dispute, nor from what HiCoach held of a lesson's payment, which is no part of its refund.
    # What HiCoach held of a class's payment is that very refund. HiCoach's own refund (LateGiveBack) never came off the
    # coach, so what came off the coach for the dispute covers it too.
    def self.beyond_coach(paid)
      paid.card_disputes.select(&:money_taken?).sum do |dispute|
        dispute.amount_cents - (hicoach_paid?(paid) ? 0 : dispute.taken_cents) - (paid.group_class_place ? 0 : from_held_cents(dispute))
      end
    end
    private_class_method :beyond_coach

    # What HiCoach still held of the payment when the bank took this dispute's money, that nobody had earned: what a lesson
    # didn't cost (LeftOverPayment), or what goes back to the card after a class (ClassCharge) and hasn't gone. What staff
    # had settled before that isn't held any more, also when the bank had only asked about the payment until then.
    def self.held_cents(dispute) = held(dispute.card_payment).sum { _1.held_at(taken_at(dispute)) }
    private_class_method :held_cents

    def self.held(payment) = [ payment.left_over_payment, *(payment.card_refunds if payment.group_class_place) ].compact
    private_class_method :held

    # A dispute from before taken_at was kept has only the time HiCoach first heard of it.
    def self.taken_at(dispute) = dispute.taken_at || dispute.opened_at
    private_class_method :taken_at

    # What the bank took with this dispute from what HiCoach still held of a lesson's or class place's payment. Disputes of
    # one payment share it: the one whose money was taken first has it first.
    def self.from_held_cents(dispute)
      return 0 unless dispute.card_payment && dispute.money_taken?

      used = 0
      dispute.card_payment.card_disputes.select(&:money_taken?).sort_by { [ taken_at(_1), _1.id ] }.each do |each|
        part = [ held_cents(each) - used, 0 ].max.clamp(..each.amount_cents)
        return part if each == dispute

        used += part
      end
      0
    end

    # What the bank has now of what HiCoach still held of a lesson's payment, and of each refund that failed:
    # { LeftOverPayment or CardRefund => cents }. Of the refunds, what waits for staff comes first, then what they settled
    # last. One settled before the bank took the money was given to the student another way.
    # Not for a package or a month that was paid: there staff judge themselves what is still the student's.
    def self.bank_has(paid)
      return {} unless paid && (paid.is_a?(CardPayment) || !paid.paid?)

      taken = paid.card_disputes.select(&:money_taken?)
      has = {}
      if taken.any? && (left = paid.try(:left_over_payment))
        has[left] = [ left.held_at(taken.map { taken_at(_1) }.min), taken.sum { from_held_cents(_1) } ].min
      end
      used = has.values.sum
      paid.card_refunds.select(&:failed?).sort_by { -(_1.settled_at || Time.current + 1.day).to_f }.each do |refund|
        there = taken.select { |dispute| refund.settled_at.nil? || taken_at(dispute) <= refund.settled_at }
        # HiCoach's own refund (LateGiveBack) never came off the coach, so all that the bank gave back covers it.
        has[refund] = (there.sum { hicoach_paid?(paid) ? _1.amount_cents : _1.amount_cents - _1.taken_cents } - used).clamp(0, refund.amount_cents)
        used += has[refund]
      end
      has
    end

    # For HiCoach's staff, beside the disputed amount of a lesson or class place: what the dispute has done, that
    # the student gets more back than they paid when a refund had gone to the card too, and what of it HiCoach bears.
    # Nil when nothing.
    def self.note(dispute)
      return nothing_bought_note(dispute) if dispute.nothing_bought?
      return for_nothing_note(dispute) if dispute.card_payment&.paid_for_nothing?
      return unless dispute.money_taken?

      paid = dispute.paid
      by_hand, others = paid.card_refunds.partition(&:settled_by_hand?)
      waiting, others = others.partition { _1.status == "starting" }
      failed, sent = others.partition(&:failed?).map { |refunds| refunds.sum(&:amount_cents) }
      late, failed = failed, 0 if failed.positive? && hicoach_paid?(paid)
      back = sent + dispute.amount_cents
      if sent.positive? && back > paid.charged_cents
        twice = "#{Copy.money(sent)} of this payment was already refunded to the card, so the student gets #{Copy.money(back)} back " \
                "for the #{Copy.money(paid.charged_cents)} they paid"
      end
      hand = [ not_sent_note(waiting), by_hand_note(by_hand) ].compact.join("; ").presence
      settle = if dispute.class_month then month_note(dispute)
      elsif unearned?(dispute) then taken_early_note(dispute)
      end
      return [ settle, ("#{twice}: look at it by hand" if twice), hand ].compact.join("; ") if settle

      [ wallet_note(dispute), twice, *shared_note(dispute, failed, (by_hand + waiting).sum(&:amount_cents)), (late_note(dispute, late) if late), hand ].compact.join("; ")
    end

    # A refund staff had settled by hand: with it and the bank's money the student can have it twice.
    def self.by_hand_note(refunds)
      "#{Copy.money(refunds.sum(&:amount_cents))} was already settled by hand (see Disagreements): check that nobody got it twice" if refunds.any?
    end

    # Refunds Airwallex doesn't have yet. The bank has the payment, so the next run (CardRefundsJob) doesn't send them.
    def self.not_sent_note(refunds)
      "#{Copy.money(refunds.sum(&:amount_cents))} that HiCoach gave back isn't sent yet: look here again in 10 minutes" if refunds.any?
    end

    # Its money went back to the card, or waits to: if the bank gives it back too, the student has it twice.
    def self.nothing_bought_note(dispute)
      paid = dispute.paid
      waiting, sent = paid.card_refunds.reject(&:settled_by_hand?).partition { _1.failed? || _1.status == "starting" }.map { |refunds| refunds.sum(&:amount_cents) }
      [ "nothing was bought with this payment, so nothing comes off the coach's wallet",
        ("#{Copy.money(sent)} was already sent back, so say that in the answer at Airwallex" if sent.positive?),
        ("#{Copy.money(waiting)} to give back isn't sent while the bank has it: see Disagreements" if waiting.positive?),
        by_hand_note(paid.card_refunds.select(&:settled_by_hand?)) ].compact.join("; ")
    end
    private_class_method :nothing_bought_note

    # The money is on the Unpaid page as well (LeftOverPayment): what staff do there, so that nobody has it twice.
    def self.for_nothing_note(dispute)
      left = dispute.card_payment.left_over_payment
      return "HiCoach has no record that this money was taken, so nothing comes off the coach's wallet: look at the payment in Airwallex's web app" unless left

      back = dispute.card_payment.card_disputes.select(&:money_taken?).sum(&:amount_cents)
      still = left.still_cents - back
      then_do = if left.settled? then "it was already marked settled on the Unpaid page: check that nobody got it twice"
      elsif !dispute.over? then "wait until the dispute is over, then settle it on the Unpaid page"
      elsif back.zero? then "settle it on the Unpaid page"
      elsif still.positive? then "the bank gave #{Copy.money(back)} of it back, so settle the other #{Copy.money(still)} on the Unpaid page"
      else "the bank gave all of it back, so mark it settled on the Unpaid page"
      end
      "this money paid for nothing, so nothing comes off the coach's wallet; #{then_do}"
    end
    private_class_method :for_nothing_note

    # Money the coach has been paid nothing for: it paid for nothing, or was taken before a lesson (TakenEarly). Nothing comes
    # off their wallet.
    def self.unearned?(dispute)
      payment = dispute.card_payment
      return true if payment&.paid_for_nothing?

      payment&.taken_early_at.present? && dispute.coach_earnings.none? &&
        (payment.status == "credited" || CoachEarning.about(payment.subject).where(source: %w[lesson_charge cancellation_charge class_charge]).none?)
    end

    # While the lesson is ahead nothing is settled by hand: once it is charged, the next look at the dispute (DisputesJob)
    # takes the money off the coach.
    def self.taken_early_note(dispute)
      payment = dispute.card_payment
      if payment.held?
        return "it was taken before the #{payment.noun}, which hasn't been charged yet. Nothing is off the coach's wallet yet: " \
               "once the #{payment.noun} is charged it comes off by itself, so don't settle it by hand"
      end

      "#{settle_words(dispute)}. It was taken before the #{payment.noun}: the lesson didn't go ahead. Nothing is off the coach's wallet"
    end

    # Whether what went back to the card was HiCoach's to pay (Disagreements::LateGiveBack), so the coach hasn't given it back.
    def self.hicoach_paid?(paid) = paid.try(:lesson)&.disagreement&.hicoach_pays? || false

    # Money HiCoach gave back itself that never reached the card, while the bank gives the student money back too.
    def self.late_note(dispute, failed)
      covered = dispute.amount_cents - from_held_cents(dispute)
      return if covered.zero?

      left = failed - covered
      "HiCoach's own refund of #{Copy.money(failed)} didn't go through: don't send it again" \
        "#{", and give the student the other #{Copy.money(left)} by hand" if left.positive?}"
    end
    private_class_method :late_note

    def self.wallet_note(dispute)
      case dispute.taken_cents
      when dispute.amount_cents then "off the coach's wallet"
      when 0 then "nothing more off the coach's wallet"
      else "#{Copy.money(dispute.taken_cents)} of it off the coach's wallet"
      end
    end
    private_class_method :wallet_note

    # Why less than the disputed amount came off the coach. failed: refunds that came off the wallet and never reached
    # the card, so nothing went back twice for them. by_hand: those staff settled another way, or that aren't sent yet.
    def self.shared_note(dispute, failed, by_hand)
      held = from_held_cents(dispute)
      # A class's refund that didn't go is what was held, and never came off the coach.
      failed = by_hand = 0 if dispute.card_payment.group_class_place && held.positive?
      less = dispute.amount_cents - dispute.taken_cents - held
      borne = less - failed - by_hand
      [ ("#{Copy.money(held)} comes from what HiCoach still held of this payment, so don't give that back again" if held.positive?),
        ("the coach had given back #{Copy.money(failed)} for a refund that didn't go through: don't send it again#{owed_note(dispute, failed)}" if less.positive? && failed.positive?),
        ("HiCoach bears #{Copy.money(borne)}" if borne.positive?) ]
    end
    private_class_method :shared_note

    # The part of a failed refund that the bank's disputes of the payment didn't take: off the coach, not with the student.
    def self.owed_note(dispute, failed)
      owed = failed - beyond_coach(dispute.paid)
      return unless owed.positive?

      ". #{Copy.money(owed)} of it is still the student's, so settle that by hand#{" once the dispute is over" unless dispute.over?}"
    end
    private_class_method :owed_note

    # Not while the bank could still give the money back: the student would have it twice.
    def self.settle_words(dispute) = dispute.over? ? "settle it by hand" : "wait until the dispute is over, then settle it by hand"

    # What staff need to settle a month by hand: how much of it is over, and what the coach was paid for that. A class
    # whose money is the student's again (cancelled by the coach) isn't one of them.
    def self.month_note(dispute)
      month = dispute.class_month
      settle = settle_words(dispute)
      classes = month.shares.reject { _1.status == "back" }
      return "#{settle}. The coach cancelled every class of it" if classes.empty?

      over = classes.select { _1.status == "earned" }
      done = "#{over.size} of its #{classes.size} #{"class".pluralize(classes.size)} #{over.one? ? "is" : "are"} over"
      paid = ", and #{Copy.money(over.sum(&:coach_cents))} for #{over.one? ? "it" : "them"} went to the coach's wallet" if over.any?
      "#{settle}. #{done}#{paid}"
    end
    private_class_method :settle_words, :month_note, :taken_early_note

    def self.use_up(withdrawal)
      return withdrawal.destroy! if withdrawal.payouts.none?

      withdrawal.update!(status: "used_up", amount_cents: 0, reduced_cents: withdrawal.reduced_cents + withdrawal.amount_cents)
      withdrawal.coach_earnings.update_all(withdrawal_id: nil)
    end
    private_class_method :use_up

    # The CardDispute, or nil. Raises Unavailable when Airwallex can't be asked.
    def call
      found = Payments.gateway.dispute(@airwallex_id)
      return if found.intent_id.blank?

      # Money taken early that became credit has both: the dispute is of the credit (TakenEarly). One that failed too:
      # Airwallex can have taken its money, which then goes back to the card (nothing_bought?).
      purchase = PackagePurchase.where(status: %w[paid failed]).find_by(intent_id: found.intent_id)
      # Whatever HiCoach has it as: a bank disputes only money that was taken.
      payment = CardPayment.find_by(intent_id: found.intent_id) unless purchase
      month = ClassMonth.where(status: %w[paid failed]).find_by(intent_id: found.intent_id) unless payment || purchase
      return unless payment || purchase || month

      coach = payment ? payment.occasion.coach_profile : (purchase || month).coach_profile
      settled = CoachLock.with(coach) do
        # Asked again under the lock: the first answer only said whose lock to take. Of two messages
        # about one dispute, whichever writes last then writes what Airwallex said last, not an older answer.
        told = told_it_may_come_back?
        # Locked: money that pays for something just now (Sync) has either paid it before this reads it, or sees the dispute.
        payment&.lock!
        paid = payment || purchase || month
        had = bank_has(paid)
        dispute = record(Payments.gateway.dispute(@airwallex_id), paid)
        if payment
          # The others too: one that goes back can leave more for another to take.
          [ dispute, *payment.card_disputes.where.not(id: dispute.id) ].each { settle(_1, payment, coach) }
        end
        list_again(had, bank_has(paid))
        next dispute if month || dispute.nothing_bought?

        if purchase
          ::Packages::Chargeback.settle(purchase, now: @now)
          dispute.reload
        end
        tell_lost(dispute, coach) if told && dispute.over? && dispute.money_taken?
        dispute
      end
      purchase&.card_refunds&.each { ::Packages::PayBack.follow_up(_1) }
      report_came_back(settled)
      settled
    end

    # The error report, which emails staff.
    class CameBack < StandardError; end

    private

    # Read afresh. A credit's purchase can be gone by now: record says so.
    def bank_has(paid) = self.class.bank_has(paid.class.find_by(id: paid.id))

    # A dispute can still be won after it was lost. Staff have settled the money by then, so what the bank gives back of it
    # would be on no list. had, has: what the bank had, and has now (bank_has).
    def list_again(had, has)
      @came_back = had.sum do |each, cents|
        back = cents - has.fetch(each, 0)
        next 0 unless back.positive? && each.lock!.settled_at

        each.list_again(cents)
        back
      end
    end

    def report_came_back(dispute)
      return unless @came_back.positive?

      Rails.error.report(CameBack.new("#{Copy.money(@came_back)} came back from the bank after staff had settled it by hand: it is the student's. " \
                                      "It is on the Unpaid page, or the Disagreements page for a refund, again."),
                         handled: true, context: { came_back: "CardDispute #{dispute.id}" })
    end

    # paid: the CardPayment, the PackagePurchase or the ClassMonth the dispute is of.
    def record(found, paid)
      dispute = CardDispute.find_or_initialize_by(airwallex_id: found.id)
      dispute.update!(card_payment: (paid if paid.is_a?(CardPayment)), package_purchase: (paid if paid.is_a?(PackagePurchase)),
                      class_month: (paid if paid.is_a?(ClassMonth)),
                      stage: found.stage, status: found.status, reason: found.reason,
                      amount_cents: amount(found, paid), respond_by: found.respond_by, opened_at: dispute.opened_at || @now)
      dispute
    end

    # What is disputed, never more than was charged; the whole charge when Airwallex gives no
    # amount in Singapore dollars.
    def amount(found, payment)
      paid = payment.try(:card_payment) || payment
      charged = paid.taken_cents
      found.currency == CURRENCY && found.amount_cents.positive? ? [ found.amount_cents, charged ].min : charged
    end

    # Whether the coach has read of this dispute while it was open, so "goes back if the dispute is won".
    def told_it_may_come_back?
      before = CardDispute.find_by(airwallex_id: @airwallex_id)
      before.present? && !before.over? && before.money_taken? && before.off_coach?
    end

    # It doesn't come back. Said once for a dispute, also when the bank takes it further and it is lost again.
    def tell_lost(dispute, coach)
      kind = dispute.package_purchase ? "package_dispute_lost" : "lesson_dispute_lost"
      return if Notification.where(user: coach.user, kind: kind).exists?([ "data->>'dispute_id' = ?", dispute.id ])

      data = dispute.package_purchase ? ::Packages::Chargeback.lost_data(dispute) : lesson_data(dispute.card_payment, dispute.reload.taken_cents)
      Notify.record(user: coach.user, kind: kind, lesson: dispute.lesson, data: data.merge(dispute_id: dispute.id))
    end

    def lesson_data(payment, cents)
      { starts_at: payment.occasion.starts_at.in_time_zone.iso8601, ends_at: payment.occasion.ends_at.in_time_zone.iso8601,
        amount_cents: cents, student_name: payment.learner.name }
    end

    # Makes the wallet's entries for this dispute add up to what it takes now.
    # Not for money taken early that has earned the coach nothing: a later message about the dispute finds it if it has.
    def settle(dispute, payment, coach)
      return if self.class.unearned?(dispute)

      from_coach = dispute.amount_cents - self.class.from_held_cents(dispute)
      change = (dispute.money_taken? ? -[ from_coach, left_to_take(dispute, payment) ].min : 0) - dispute.coach_earnings.sum(:amount_cents)
      return if change.zero?

      taken = change.negative?
      CoachEarning.create!(coach_profile: coach, lesson: payment.lesson, group_class_place: payment.group_class_place,
                           card_dispute: dispute, earned_at: @now,
                           source: taken ? "chargeback" : "chargeback_returned", amount_cents: change)
      self.class.recover(coach, @now) if taken
      Notify.record(user: coach.user, kind: taken ? "lesson_charge_disputed" : "lesson_dispute_returned", lesson: payment.lesson,
                    data: lesson_data(payment, change.abs).merge(over: dispute.over?))
    end

    # What of the charge the coach hasn't given back yet, for a refund or another dispute. A refund came off the wallet
    # when it was decided (Disagreements::GiveBack), so one that failed counts too; one HiCoach paid didn't. What nobody
    # earned of money taken early (LeftOverPayment) is never the coach's to give back.
    def left_to_take(dispute, payment)
      others = CoachEarning.where(card_dispute: payment.card_disputes.where.not(id: dispute.id)).sum(:amount_cents)
      refunded = self.class.hicoach_paid?(payment) ? 0 : payment.card_refunds.sum(:amount_cents)
      [ payment.earned_from_cents - refunded + others, 0 ].max
    end
  end
end
