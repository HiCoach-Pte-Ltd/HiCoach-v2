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
  # - What HiCoach still holds of a payment, that the lesson or class didn't cost, pays first (parts, M148, M250). Staff give
  #   the student the rest of it and mark it as settled.
  # - When the dispute is won or dropped, the amount goes back (chargeback_returned). What staff had settled by hand
  #   because the bank had the money is on their list again, and they are told (CameBack).
  # - What HiCoach refunded in Airwallex's web app for an enquiry it accepted comes off in the same way, once staff record
  #   it (record_refund). It stays off: the student has it, whatever the bank does next. When the bank then takes the same
  #   money too, under that dispute or another, it comes off once (in_all, M178).
  # - Credit the student was given back for the lesson, and hasn't used, is taken while the bank has the money
  #   (CreditGivenBack; Joshua, M128).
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
    NO_REFUND_TO_RECORD = "There is no refund to record for this one.".freeze

    def initialize(airwallex_id, now:)
      @airwallex_id = airwallex_id
      @now = now
    end

    # A wallet below zero is made up from withdrawals not yet paid, the latest first: one that is
    # used up is removed, or kept for staff once it was sent (Withdrawal, used_up), and its earnings can be
    # withdrawn again later. One whose transfer is with
    # Airwallex can't be changed any more; one whose transfer failed can (Payouts::Outcome asks for
    # this again when a transfer fails). Call it inside CoachLock.
    # Returns each withdrawal made smaller, for the coach's notice of a dispute: what it was and what it is now.
    def self.recover(coach, now)
      smaller = []
      short = -Coach::Wallet.available_cents(coach, now)
      coach.withdrawals.to_send.order(requested_at: :desc, id: :desc).each do |withdrawal|
        break unless short.positive?

        take = [ short, withdrawal.amount_cents ].min
        smaller << { "was_cents" => withdrawal.amount_cents, "cents" => withdrawal.amount_cents - take }
        if take == withdrawal.amount_cents
          use_up(withdrawal)
        else
          withdrawal.update!(amount_cents: withdrawal.amount_cents - take, reduced_cents: withdrawal.reduced_cents + take)
        end
        short -= take
      end
      smaller
    end

    # Why a refund (CardRefund) can't be sent to the card, for HiCoach's staff, or nil when it can: money the student's
    # bank has, or may still give back, would go back twice. Once a lesson's dispute is lost, a refund goes only when the
    # coach gave the bank's money back besides it; else what is left of it is settled by hand, as owed_note says.
    def self.why_no_refund(refund)
      paid = refund.paid
      disputes = disputes_of(paid)
      name = Copy.first_name(paid.payer.name)
      sum = Copy.money(refund.amount_cents)
      open = disputes.reject(&:over?)
      taken = disputes.select(&:money_taken?)
      # A package's disputes can be the same money twice.
      bought = disputes.filter_map(&:package_purchase).find(&:paid?)
      gave = bought ? ::Packages::Chargeback.bank_cents(bought, taken) : taken.sum(&:amount_cents)
      bank = "The bank gave #{name} #{Copy.money(gave)} of this payment back"
      if open.any?
        # An old enquiry beside a dispute that is lost.
        return "#{bank}, and another enquiry about it is still open, so #{sum} can't be sent from here. Ask Airwallex whether the bank can " \
               "take more, then settle by hand what is still #{name}'s." if taken.any? && open.all?(&:may_never_end?)

        now = "#{name} disputed this payment with the bank, so #{sum} can't be sent now: the bank could give it back too. "
        return "#{now}Airwallex may never say how this one ends, so ask them. Once they say the bank won't take the money, " \
               "end the enquiry on the Disputes page. Then you can send it here." if open.all?(&:may_never_end?)

        return "#{now}Wait until the dispute is over. If it is won or dropped, send it then. If it is lost, this page says what to do."
      end

      # Accepting an enquiry (RFI) means that HiCoach refunds it there.
      if disputes.any? { _1.accepted_enquiry? || _1.refunded_cents.positive? }
        whole = bought && bought == paid ? ::Packages::Chargeback.paid_cents(paid) : (refund.card_payment ? paid.charged_cents : paid.taken_cents)
        # Beside another dispute of the payment that the bank won.
        return "#{bank}, which is all of it, so the #{sum} isn't sent any more." if gave >= whole
        return "#{name} already got all of this payment back, so the #{sum} isn't sent any more." if (disputes.sum(&:refunded_cents) + gave) >= whole
        # What HiCoach held paid for the enquiry's refund first, so the student has that part of this one (parts, M250).
        had = in_its_place(refund)
        if had.positive? && taken.empty?
          left = refund.amount_cents - had
          said = "HiCoach refunded #{Copy.money(disputes.sum(&:refunded_cents))} of this payment for the bank's enquiry, and #{Copy.money(had)} of that is from this refund"
          return left.positive? ? "#{said}. #{Copy.money(left)} of the #{sum} is still #{name}'s, so settle that by hand." : "#{said}, so the #{sum} isn't sent any more."
        end
        # What is recorded for the enquiry and stands in for this refund, as the student reads it (Student::PaymentLine). Never for a
        # distance charge's own refund, nor beside another refund that hasn't gone back: what is recorded stands in for both.
        alone = refund.card_payment && !refund.left_over_payment && paid.earned_refunds.all? { _1 == refund || _1.done? }
        got = disputes.sum(&:stands_in_cents)
        return "HiCoach accepted the bank's enquiry about this payment at Airwallex, and #{Copy.money(got)} is recorded as refunded there, so #{sum} can't be sent from " \
               "here: #{Copy.money(refund.amount_cents - got)} of it is still #{name}'s. Refund only that at Airwallex, or settle it another way. Then mark " \
               "it settled by hand." if taken.empty? && alone && got.positive? && got < refund.amount_cents
        return "HiCoach accepted the bank's enquiry about this payment at Airwallex, and its refund is made there, so #{sum} can't be sent from here: " \
               "#{name} could get it twice. Check in Airwallex's web app that #{name} got it, or refund it there. Then mark it settled by hand." if taken.empty?

        return "#{bank}, and HiCoach accepted an enquiry about it too, so #{sum} can't be sent from here. Check in Airwallex's web app what " \
               "#{name} got, then settle by hand what is still #{name}'s."
      end
      return if taken.empty?

      # Nothing was bought: all of it was the student's, so what the bank gave back is part of the refund. So is the
      # distance charge of a payment that became credit (TakenEarly): it went back with the rest.
      if taken.first.card_payment || taken.first.nothing_bought? || (paid.is_a?(CardPayment) && gave >= paid.charged_cents)
        covered = covered_cents(refund)
      # Given back for a lesson its credit paid for: the student doesn't owe that credit then (Packages::Chargeback).
      elsif refund.disagreement_id && ::Packages::Chargeback.whole?(paid, taken)
        return "#{bank}, which is all of it, so the #{sum} isn't sent any more."
      else return "#{bank}, so #{sum} can't be sent from here. Settle by hand what is still #{name}'s."
      end
      return if covered.zero?

      left = refund.amount_cents - covered
      left.positive? ? "#{bank}. #{Copy.money(left)} of the #{sum} is still #{name}'s, so settle that by hand." : "#{bank}, so the #{sum} isn't sent any more."
    end

    # How much of a refund was refunded for the bank's enquiries in its place. In a class what it didn't cost is itself a refund
    # that failed, so what is recorded first stands in for what staff gave back, then for that (stood_in_for_held). Without
    # such money it is 0 for what staff gave back: other words say it (why_no_refund).
    def self.in_its_place(refund)
      paid = refund.paid
      # A package or a month has nothing held apart (held), and nothing recorded in its place.
      return 0 unless paid.is_a?(CardPayment)

      if held(paid).include?(refund) || (refund.card_payment && held(paid).any? { _1.is_a?(CardRefund) && _1.over_class_cost? && _1.failed? })
        enquiry_paid_cents(refund)
      else 0
      end
    end
    private_class_method :in_its_place

    # The same, also for what staff gave back of a lesson. Staff who settle the refund by hand gave the student only the rest.
    def self.enquiry_paid_cents(refund)
      return 0 unless (payment = refund.card_payment)

      all = held(payment)
      return stood_in_for_given(payment).fetch(refund, 0) unless all.include?(refund)

      given = stood_in_for_given(payment).values.sum
      share_out(all.grep(CardRefund), payment, enquiries_from_held(payment) + stood_in_for_held(payment), less: given).fetch(refund, 0)
    end

    # Which of these refunds what was recorded for the bank's enquiries stands in for, cents in all: { CardRefund => cents }. Those
    # settled by hand come first, each only for what was recorded before that: staff gave the student the rest. less: what of
    # the recorded was for others.
    def self.share_out(refunds, payment, cents, less: 0)
      recorded = payment.card_disputes.select { _1.refunded_cents.positive? }.flat_map(&:refunds_recorded)
      refunds.sort_by { [ _1.settled_at ? 0 : 1, _1.settled_at || _1.created_at, _1.id ] }.each_with_object({}) do |refund, shares|
        by_then = refund.settled_at ? recorded.sum { |at, sum| at <= refund.settled_at ? sum : 0 } - less : cents
        shares[refund] = ([ by_then, cents ].min - shares.values.sum).clamp(0, refund.amount_cents)
      end
    end
    private_class_method :share_out

    # What was recorded for the enquiries in place of what staff gave back, which was off the coach already.
    def self.stood_in_for_given(payment)
      given = payment.earned_refunds.select { _1.failed? && !_1.over_class_cost? }
      share_out(given, payment, payment.card_disputes.sum(&:stands_in_cents))
    end
    private_class_method :stood_in_for_given

    # How much of a refund the bank's money makes up for, as far as is known.
    def self.covered_cents(refund)
      paid, taken = refund.paid, disputes_of(refund.paid).select(&:money_taken?)
      bought = taken.filter_map(&:package_purchase).find(&:paid?)
      return ::Packages::Chargeback.bank_cents(bought, taken) if bought
      return taken.sum(&:amount_cents) unless refund.card_payment

      held(paid).include?(refund) ? paid.card_disputes.sum { from_held_cents(_1) } : beyond_coach(paid)
    end
    private_class_method :covered_cents

    # What staff most likely paid when they settle it by hand: what the bank's money leaves of it, or all of it when it
    # leaves nothing, for then they paid before the bank did. With a refund recorded for the bank's enquiry, what that leaves.
    def self.still_theirs_cents(refund)
      had = enquiry_paid_cents(refund)
      return refund.amount_cents - had if had.positive? && disputes_of(refund.paid).none?(&:money_taken?)

      left = refund.amount_cents - covered_cents(refund)
      left.positive? ? left : refund.amount_cents
    end

    # Whether staff can mark it settled by hand (SendRefund.by_hand!): not while a dispute that will end is open, when the
    # bank could still give the same money back.
    def self.can_settle?(refund) = disputes_of(refund.paid).all? { _1.over? || _1.may_never_end? }

    # Once money taken before a lesson has become credit, the bank's disputes of it are the credit's (call).
    def self.disputes_of(paid)
      paid.is_a?(CardPayment) ? paid.card_disputes + PackagePurchase.where(card_payment: paid).flat_map(&:card_disputes) : paid.card_disputes
    end

    # Staff end an enquiry Airwallex never says the end of, once Airwallex has told them the bank won't take the money: the
    # student can close their account, a removed coach's wallet is paid out and a refund can be sent. Moves no money.
    # Airwallex is asked first where it stands. Raises Admin::Refused, or Unavailable when Airwallex can't be asked.
    def self.end_enquiry!(dispute, note:, by:, now:)
      raise Admin::Refused, "Only staff named to approve payouts can end an enquiry." unless StaffMember.approves_payouts?(by)
      raise Admin::Refused, "Write what Airwallex told you." if note.blank?
      raise Admin::Refused, "Keep it to #{SendRefund::NOTE_LENGTH} characters." if note.length > SendRefund::NOTE_LENGTH

      new(dispute.airwallex_id, now: now).call
      CoachLock.with(dispute.coach_profile) do
        dispute.reload
        raise Admin::Refused, "This one can't be ended by hand. Airwallex says: #{dispute.standing}." unless dispute.may_never_end?

        dispute.update!(ended_by: by, ended_at: now, ended_note: note, ended_as: dispute.state)
      end
      dispute
    end

    # What the bank gave back of a lesson's payment that stands in for a refund of what was earned: it didn't come off the
    # coach for the dispute, nor from what HiCoach held. HiCoach's own refund (LateGiveBack) never came off the coach, so
    # what came off the coach for the dispute covers that too.
    def self.beyond_coach(paid)
      taken = paid.card_disputes.select(&:money_taken?)
      beyond = taken.sum(&:amount_cents) - taken.sum { from_held_cents(_1) }
      return beyond if hicoach_paid?(paid)

      off = taken.sum(&:taken_cents)
      # Of the refund, HiCoach made up a part to the coach (Disagreements::MakeUp), and the bank then took that from the coach.
      made_up = made_up(paid)
      again = made_up.positive? ? (off + coach_gave_back(paid) - paid.earned_from_cents).clamp(0, made_up) : 0
      beyond - off + again
    end
    private_class_method :beyond_coach

    # What of a lesson's or place's payment went back to the card, and came off the coach for it: also what was given back at
    # Airwallex by hand, when staff said that the coach pays it (Disagreements::Decide).
    def self.coach_gave_back(payment)
      (hicoach_paid?(payment) ? 0 : payment.earned_refunds.sum(&:amount_cents)) + payment.subject&.disagreement&.by_hand_coach_cents.to_i
    end

    # What of that HiCoach made up to the coach. What a package gave back (Disagreements::GiveBack) isn't this payment's.
    def self.made_up(payment) = [ payment.subject&.disagreement&.made_up_cents.to_i, coach_gave_back(payment) ].min

    # What of a payment nobody earned, and HiCoach holds until it has gone back: what a lesson didn't cost (LeftOverPayment,
    # or its refund once it goes back to the card), or what a class didn't cost (CardRefund#over_class_cost?).
    def self.held(payment)
      left = payment.left_over_payment
      [ left&.card_refund || left, *payment.card_refunds.select(&:over_class_cost?) ].compact
    end
    private_class_method :held

    # What HiCoach still held of the payment at that time: when the bank took a dispute's money, or staff recorded a refund for
    # its enquiry. What staff had settled before that isn't held any more, also when the bank had only asked about the
    # payment until then.
    def self.held_cents(payment, at) = held(payment).sum { _1.held_at(at) }
    private_class_method :held_cents

    # A dispute from before taken_at was kept has only the time HiCoach first heard of it.
    def self.taken_at(dispute) = dispute.taken_at || dispute.opened_at
    private_class_method :taken_at

    # What was refunded for the bank's enquiries in place of what HiCoach held (stands_in_cents). It first stands in for what
    # staff gave back of a class, which was off the coach already.
    def self.stood_in_for_held(payment)
      payment.card_disputes.sum(&:stands_in_cents) - stood_in_for_given(payment).values.sum
    end
    private_class_method :stood_in_for_held

    # What the bank took, and what HiCoach refunded for the enquiries it accepted. Money the bank takes after such an enquiry
    # came is the same money, whichever number Airwallex gives it, so it counts once: but not as far as the bank had asked
    # about more than was refunded, nor what it had before the enquiry (taken_before_ids). Without what a refund that failed
    # had taken off already.
    def self.in_all(disputes)
      taken = disputes.select(&:money_taken?).to_h { [ _1.airwallex_id, _1.amount_cents ] }
      went = taken.values.sum + disputes.sum(&:newly_refunded_cents)
      # Uses up to `most` of what the bank took after this enquiry came, and says how much.
      use = lambda do |enquiry, most|
        taken.except(*enquiry.taken_before_ids).sum do |id, cents|
          part = [ cents, most ].min
          taken[id] -= part
          most -= part
          part
        end
      end
      enquiries = disputes.select { _1.enquired_cents.positive? }.sort_by(&:opened_at).reverse
      enquiries.each { use.(_1, [ _1.enquired_cents - _1.refunded_cents, 0 ].max) }
      went - enquiries.sum { use.(_1, _1.refunded_cents) }
    end
    private_class_method :in_all

    # What each dispute of a lesson's or class place's payment takes: { CardDispute => Part }.
    # - bank_held: of what the bank took, the part that comes from what HiCoach still held of the payment (M148).
    # - refund_held: the same of what HiCoach refunded for the bank's enquiry (M250).
    # - coach: from the coach at most.
    # Whichever money went first has what was held first.
    Part = Data.define(:bank_held, :refund_held, :coach)

    def self.parts(payment)
      disputes = payment.card_disputes.sort_by { [ [ _1.taken_at, _1.refund_recorded_at ].compact.min || _1.opened_at, _1.refund_recorded_at ? 0 : 1, _1.id ] }
      left = in_all(disputes)
      from_bank = left - disputes.sum(&:newly_refunded_cents)
      went = disputes.select(&:money_taken?).sort_by { [ taken_at(_1), _1.id ] }.map do |dispute|
        share = [ dispute.amount_cents, from_bank ].min
        from_bank -= share
        [ taken_at(dispute), dispute, :bank, share ]
      end
      went += disputes.flat_map { |dispute| dispute.newly_refunded.map { |at, cents| [ at, dispute, :refund, cents ] } }
      used = stood_in_for_held(payment)
      from_held = Hash.new(0)
      went.sort_by { |at, dispute, what, _| [ at, dispute.id, what ] }.each do |at, dispute, what, cents|
        part = (held_cents(payment, at) - used).clamp(0, cents)
        used += part
        from_held[[ dispute, what ]] += part
      end
      left -= from_held.values.sum
      again = made_up_before(payment)
      disputes.to_h do |dispute|
        bank, refund = %i[bank refund].map { from_held[[ dispute, _1 ]] }
        coach = [ (dispute.money_taken? ? dispute.amount_cents : 0) + dispute.newly_refunded_cents - bank - refund, left ].min
        left -= coach
        [ dispute, Part.new(bank_held: bank, refund_held: refund, coach: coach + again.fetch(dispute, 0)) ]
      end
    end

    # What was refunded for the bank's enquiries in place of a refund that failed is off the coach already, but not what HiCoach
    # had made up of that refund (made_up): { CardDispute => cents }, which comes off as any refund for an enquiry does. It
    # changes nothing for the student, who has all of it in place of the refund (stands_in_cents).
    def self.made_up_before(payment)
      return {} unless (made_up = made_up(payment)).positive?

      failed = payment.earned_refunds.select { _1.failed? && !_1.over_class_cost? }.sum(&:amount_cents)
      still_off = [ failed - made_up, 0 ].max
      payment.card_disputes.sort_by { [ _1.refund_recorded_at || _1.opened_at, _1.id ] }.to_h do |dispute|
        stood_in = dispute.stands_in_cents - stood_in_for_held_by(dispute)
        off = [ stood_in, still_off ].min
        still_off -= off
        [ dispute, stood_in - off ]
      end
    end
    private_class_method :made_up_before

    # Of what the bank took.
    def self.from_held_cents(dispute) = dispute.card_payment ? parts(dispute.card_payment).fetch(dispute).bank_held : 0

    # Of what HiCoach refunded for the enquiries about a payment.
    def self.enquiries_from_held(payment) = payment.card_disputes.any? { _1.refunded_cents.positive? } ? parts(payment).values.sum(&:refund_held) : 0

    # What HiCoach holds of a payment now, that pays for a refund staff record for the bank's enquiry.
    def self.left_of_held(payment) = [ held_cents(payment, Time.current) - stood_in_for_held(payment) - payment.card_disputes.sum { all_from_held(_1) }, 0 ].max

    # Both, of one dispute.
    def self.all_from_held(dispute) = dispute.card_payment ? parts(dispute.card_payment).fetch(dispute).then { _1.bank_held + _1.refund_held } : 0
    private_class_method :all_from_held

    # Of what is recorded for this enquiry, what stood in for what a class didn't cost (stood_in_for_held): it too is with the student.
    def self.stood_in_for_held_by(dispute)
      return 0 unless (payment = dispute.card_payment) && (of_held = stood_in_for_held(payment)).positive?

      asked = payment.card_disputes.select { _1.stands_in_cents.positive? }.sort_by { [ _1.refund_recorded_at, _1.id ] }
      before = asked.take_while { _1 != dispute }.sum(&:stands_in_cents)
      gave = asked.sum(&:stands_in_cents) - of_held
      [ dispute.stands_in_cents - [ gave - before, 0 ].max, 0 ].max
    end
    private_class_method :stood_in_for_held_by

    # said: whether the note says of what a class didn't cost already that it isn't to be sent again (shared_note).
    def self.held_note(dispute, said: false)
      held = all_from_held(dispute) + (said ? 0 : stood_in_for_held_by(dispute))
      "#{Copy.money(held)} comes from what HiCoach still held of this payment, so don't give that back again" if held.positive?
    end
    private_class_method :held_note

    # What the bank has now of what HiCoach still held of a payment, and of each other refund that failed: { LeftOverPayment
    # or CardRefund => cents }. What waits for staff comes first, then what they settled last. A refund settled before the
    # bank took the money was given to the student another way, and so was what staff said HiCoach paid of it.
    # Not for a package or a month that was paid: there staff judge themselves what is still the student's.
    def self.bank_has(paid)
      return {} unless paid && (paid.is_a?(CardPayment) || !paid.paid?)

      disputes = paid.card_disputes
      taken = disputes.select(&:money_taken?)
      latest = ->(each) { -(each.settled_at || Time.current + 1.day).to_f }
      has, gone = {}, 0
      if paid.is_a?(CardPayment)
        gone = disputes.sum { from_held_cents(_1) }
        since = taken.map { taken_at(_1) }.min
        held(paid).sort_by(&latest).each { |each| gone -= has[each] = [ gone, since ? each.held_at(since) : 0, each.amount_cents - each.try(:hicoach_paid_cents).to_i ].min }
      end
      # When staff gave some of what was held themselves, the bank's money for it covers the others.
      used = -gone
      paid.card_refunds.select { _1.failed? && !has.key?(_1) }.sort_by(&latest).each do |refund|
        there = taken.select { |dispute| refund.settled_at.nil? || taken_at(dispute) <= refund.settled_at }
        # HiCoach's own refund (LateGiveBack) never came off the coach, so all that the bank gave back covers it.
        beyond = there.sum { _1.amount_cents - from_held_cents(_1) - (hicoach_paid?(paid) ? 0 : _1.taken_cents) }
        used += has[refund] = there.empty? ? 0 : (beyond - used).clamp(0, refund.amount_cents - refund.hicoach_paid_cents.to_i)
      end
      has
    end

    # For HiCoach's staff, beside the disputed amount of a lesson or class place: what the dispute has done, that
    # the student gets more back than they paid when a refund had gone to the card too, and what of it HiCoach bears.
    # Nil when nothing.
    def self.note(dispute)
      return nothing_bought_note(dispute) if dispute.nothing_bought?
      return for_nothing_note(dispute) if dispute.card_payment&.paid_for_nothing?
      return [ *([ wallet_note(dispute), held_note(dispute) ] if dispute.refunded_cents.positive?), cover_gone_note(dispute) ].compact.join("; ").presence unless dispute.money_taken?

      paid = dispute.paid
      by_hand, others = paid.card_refunds.partition(&:settled_by_hand?)
      waiting, others = others.partition { _1.status == "starting" }
      failed, sent = others.partition(&:failed?)
      # Those never came off the coach: they are of what HiCoach held.
      of_held = dispute.card_payment && paid.card_disputes.any? { all_from_held(_1).positive? } ? held(paid) : []
      failed = (failed & paid.earned_refunds) - of_held if dispute.card_payment
      failed, sent = [ failed, sent ].map { |refunds| refunds.sum(&:amount_cents) }
      late, failed = failed, 0 if failed.positive? && hicoach_paid?(paid)
      # Also what had gone back at Airwallex before staff decided a disagreement about the lesson or class.
      sent += dispute.refunded_cents + paid.try(:subject)&.disagreement&.by_hand_cents.to_i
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

      # One HiCoach pays itself never came off the coach.
      settled = by_hand + (hicoach_paid?(paid) ? [] : waiting) - of_held
      hour = "#{Copy.duration(dispute.credit_minutes)} of credit given back for the lesson taken from the student" if dispute.credit_minutes.positive?
      [ wallet_note(dispute), hour, twice, *shared_note(dispute, failed, settled.sum(&:amount_cents)), (late_note(dispute, late) if late), hand ].compact.join("; ")
    end

    # What of a refund settled by hand the bank's money covered: neither HiCoach paid it, nor its refund for the bank's enquiry.
    def self.bank_paid_cents(refund)
      rest = refund.amount_cents - (refund.hicoach_paid_cents || refund.amount_cents)
      rest.positive? ? [ rest - enquiry_paid_cents(refund), 0 ].max : 0
    end

    # Refunds staff had settled by hand. When HiCoach paid one, the student can have it twice with the bank's money. When
    # the bank's money covered it, they have it once, or not at all if the bank didn't give it to them.
    def self.by_hand_note(refunds)
      paid = refunds.sum { _1.hicoach_paid_cents || _1.amount_cents }
      covered = refunds.sum { bank_paid_cents(_1) }
      [ ("#{Copy.money(paid)} was already settled by hand, and HiCoach paid it (see Disagreements): check that nobody got it twice" if paid.positive?),
        ("#{Copy.money(covered)} was already settled by hand, because the bank's money covers it (see Disagreements): check that the bank gave it to them" if covered.positive?)
      ].compact.join("; ").presence
    end

    # Staff settled a refund because the bank's money covered it, and then HiCoach won that money back: nobody has paid it.
    def self.cover_gone_note(dispute)
      paid = dispute.paid
      return unless dispute.over? && CardDispute::TAKEN_STAGES.include?(dispute.stage) && paid.card_disputes.none?(&:money_taken?)

      refunds = paid.is_a?(PackagePurchase) ? paid.all_refunds : paid.card_refunds
      cents = refunds.select(&:settled_by_hand?).sum { bank_paid_cents(_1) }
      "#{Copy.money(cents)} was settled because the bank's money covered it, and the bank gave that back: pay #{Copy.first_name(paid.payer.name)}" if cents.positive?
    end

    # Refunds Airwallex doesn't have yet. The bank has the payment, so the next run (CardRefundsJob) doesn't send them.
    def self.not_sent_note(refunds)
      "#{Copy.money(refunds.sum(&:amount_cents))} that HiCoach gave back isn't sent yet: look here again in 10 minutes" if refunds.any?
    end

    # Its money went back to the card, or waits to: if the bank gives it back too, the student has it twice.
    def self.nothing_bought_note(dispute)
      [ "nothing was bought with this payment, so nothing comes off the coach's wallet", *went_back(dispute.paid) ].join("; ")
    end

    def self.went_back(paid)
      waiting, sent = paid.card_refunds.reject(&:settled_by_hand?).partition { _1.failed? || _1.status == "starting" }.map { |refunds| refunds.sum(&:amount_cents) }
      [ ("#{Copy.money(sent)} was already sent back, so say that in the answer at Airwallex" if sent.positive?),
        ("#{Copy.money(waiting)} to give back isn't sent while the bank has it: see Disagreements" if waiting.positive?),
        by_hand_note(paid.card_refunds.select(&:settled_by_hand?)) ].compact
    end
    private_class_method :nothing_bought_note, :went_back

    # The money is on the Unpaid page as well (LeftOverPayment): what staff do there, so that nobody has it twice. Most of
    # it can go back to the card by itself (PlaceMoneyBack), before the dispute or once HiCoach won.
    def self.for_nothing_note(dispute)
      left = dispute.card_payment.left_over_payment
      return "HiCoach has no record that this money was taken, so nothing comes off the coach's wallet: look at the payment in Airwallex's web app" unless left

      nothing = "this money paid for nothing, so nothing comes off the coach's wallet"
      return [ nothing, *went_back(dispute.card_payment) ].join("; ") if left.card_refund_id

      back = dispute.card_payment.card_disputes.select(&:money_taken?).sum(&:amount_cents)
      still = left.still_cents - back
      if_there = " if it is still there" if left.goes_back_by_itself?
      then_do = if left.settled? then "it was already marked settled on the Unpaid page: check that nobody got it twice"
      elsif !dispute.over? then "wait until the dispute is over, then settle it on the Unpaid page#{if_there}"
      elsif back.zero? then "settle it on the Unpaid page#{if_there}"
      elsif still.positive? then "the bank gave #{Copy.money(back)} of it back, so settle the other #{Copy.money(still)} on the Unpaid page"
      else "the bank gave all of it back, so mark it settled on the Unpaid page"
      end
      "#{nothing}; #{then_do}"
    end
    private_class_method :for_nothing_note

    # Money the coach has been paid nothing for: it paid for nothing, or was taken before a lesson (TakenEarly). Nothing comes
    # off their wallet.
    def self.unearned?(dispute)
      payment = dispute.card_payment
      return true if payment&.paid_for_nothing?

      payment&.taken_early_at.present? && dispute.coach_earnings.none? && payment.status != "charged"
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
      when dispute.amount_cents.. then "#{Copy.money(dispute.taken_cents)} in all off the coach's wallet"
      else "#{Copy.money(dispute.taken_cents)} of it off the coach's wallet"
      end
    end
    private_class_method :wallet_note

    # Why less than the disputed amount came off the coach. failed: refunds that came off the wallet and never reached
    # the card, so nothing went back twice for them. by_hand: those staff settled another way, or that aren't sent yet.
    def self.shared_note(dispute, failed, by_hand)
      less = dispute.amount_cents - dispute.taken_cents - all_from_held(dispute)
      borne = less - failed - by_hand + dispute.refunded_cents
      # What a class didn't cost of money taken early was never the coach's. held_note says it when the bank took it from there.
      rest = failed.positive? && dispute.paid.card_disputes.none? { all_from_held(_1).positive? } ? dispute.paid.card_refunds.select { _1.failed? && !_1.settled_by_hand? && _1.over_class_cost? }.sum(&:amount_cents) : 0
      undone = [ ("the coach had given back #{Copy.money(failed - rest)} for a refund that didn't go through" if failed > rest),
                 ("#{Copy.money(rest)} that the class didn't cost hasn't gone back to the card" if rest.positive?) ].compact.join(", and ")
      [ held_note(dispute, said: less.positive? && rest.positive?), ("#{undone}: don't send it again#{owed_note(dispute, failed)}" if less.positive? && failed.positive?),
        ("HiCoach bears #{Copy.money(borne)}" if borne.positive?), (also_refunded(dispute) if borne.positive?) ]
    end
    private_class_method :shared_note

    # The same money went to the student twice: from HiCoach for the bank's enquiry, and from the bank. When that is more than
    # they paid, the note says it already.
    def self.also_refunded(dispute)
      refunded = dispute.paid.card_disputes.sum(&:refunded_cents)
      return if refunded.zero? || dispute.refunded_cents + dispute.amount_cents > dispute.paid.charged_cents

      "HiCoach refunded #{Copy.money(refunded)} for the bank's enquiry too: ask Airwallex whether the bank gives it back"
    end
    private_class_method :also_refunded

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

    # Makes what each dispute of a lesson's payment takes fit what the coach gave back another way since
    # (Disagreements::Decide). The coach isn't told: the decision says it. Call it inside CoachLock.
    def self.settle_again(payment, now:) = new(nil, now: now).settle_again(payment)

    # A refund that Airwallex had and that then failed is HiCoach's again, so the bank's money comes from it and not from
    # the coach, who is told (SendRefund). The other way round when one that failed turns out to have gone through.
    # had: what the bank's money covered before that (bank_has). It can cover less of another refund then, which staff may have
    # settled for less already.
    def self.follow(payment, now:, had: {}) = new(nil, now: now).follow(payment, had)

    def follow(payment, had)
      return unless payment&.card_disputes&.exists?

      coach = payment.occasion.coach_profile
      CoachLock.with(coach) do
        moved = settle_all(payment.lock!, coach)
        list_again(had, bank_has(payment), because: "Another refund of this payment failed")
        settle_more(moved, payment, coach)
        tell_moved(moved, payment, coach)
      end
    end

    def settle_again(payment)
      coach = payment.occasion.coach_profile
      self.class.recover(coach, @now) if settle_all(payment, coach).values.any?(&:negative?)
    end

    # The CardDispute, or nil. Raises Unavailable when Airwallex can't be asked.
    def call
      found = Payments.gateway.dispute(@airwallex_id)
      return if found.intent_id.blank?

      payment, purchase, month = paid_with(found.intent_id)
      return unless payment || purchase || month

      coach = payment ? payment.occasion.coach_profile : (purchase || month).coach_profile
      settled = CoachLock.with(coach) do
        # Looked for again under the lock: money taken early can have become credit meanwhile, or the lesson's again, and
        # the dispute has to follow it.
        payment, purchase, month = paid_with(found.intent_id)
        # Asked again under the lock: the first answer only said whose lock to take. Of two messages
        # about one dispute, whichever writes last then writes what Airwallex said last, not an older answer.
        told = purchase ? ::Packages::Chargeback.may_come_back(purchase) : told_it_may_come_back?
        # Locked: money that pays for something just now (Sync) has either paid it before this reads it, or sees the dispute.
        payment&.lock!
        paid = payment || purchase || month
        had = bank_has(paid)
        dispute = record(Payments.gateway.dispute(@airwallex_id), paid)
        if payment
          moved = settle_all(payment, coach, first: dispute)
          CreditGivenBack.settle(payment, now: @now)
          dispute.reload
        end
        list_again(had, bank_has(paid))
        if payment
          settle_more(moved, payment, coach)
          tell_moved(moved, payment, coach)
          dispute.reload
        end
        next dispute if month || dispute.nothing_bought?

        if purchase
          ::Packages::Chargeback.settle(purchase, now: @now)
          dispute.reload
          tell_lost(told.reload, coach) if told&.reload&.off_coach? && !::Packages::Chargeback.may_come_back(purchase)
        elsif told && dispute.over? && dispute.money_taken?
          tell_lost(dispute, coach)
        end
        dispute
      end
      purchase&.card_refunds&.each { ::Packages::PayBack.follow_up(_1) }
      report_came_back(settled)
      settled
    end

    # [payment, purchase, month]: the one of them that the intent paid for, or none.
    def paid_with(intent_id)
      # Money taken early that became credit has both: the dispute is of the credit (TakenEarly). One that failed too:
      # Airwallex can have taken its money, which then goes back to the card (nothing_bought?).
      purchase = PackagePurchase.where(status: %w[paid failed]).find_by(intent_id: intent_id)
      # Whatever HiCoach has it as: a bank disputes only money that was taken.
      payment = CardPayment.find_by(intent_id: intent_id) unless purchase
      month = ClassMonth.where(status: %w[paid failed]).find_by(intent_id: intent_id) unless payment || purchase
      [ payment, purchase, month ]
    end
    private :paid_with

    # The error report, which emails staff.
    class CameBack < StandardError; end

    # Why the refund of this enquiry can't be recorded yet, for staff; nil when it can. Money taken early (TakenEarly) is the
    # coach's only once the lesson is charged: until then nothing can come off for it.
    def self.not_yet(dispute)
      return unless unearned?(dispute)

      payment = dispute.card_payment
      "#{Copy.money(payment.charged_cents)} was taken before the #{payment.noun}, and #{Copy.first_name(dispute.coach_profile.user.name)} hasn't earned it yet. " \
        "Record the refund once the #{payment.noun} on #{Copy.day_time(payment.occasion.starts_at)} is over and charged. " +
        if payment.group_class_place then "If there is nothing to pay for the place, the money is on the Unpaid page: don't give it back a second time."
        else "If it is cancelled, #{Copy.first_name(dispute.payer.name)} can get credit as well as the refund: settle that by hand."
        end
    end

    # What a refund of the payment made at Airwallex can stand in for: HiCoach's own refund that failed, and so is off the
    # wallet though the card never got it. One settled by hand is no such: the student has that money, and the page tells
    # staff not to tick the refund that settled it. What an earlier recorded refund stood in for is used up.
    def self.to_stand_in_for(payment)
      # A distance charge's refund never was off the wallet.
      failed = payment.earned_refunds.select { _1.failed? && !_1.settled_by_hand? }.sum(&:amount_cents)
      [ failed - payment.card_disputes.sum(&:stood_in_cents), 0 ].max
    end

    # The refunds of an accepted enquiry's payment (RefundMade) for staff to choose from: those that went through since the
    # enquiry came, that HiCoach didn't send itself and that aren't recorded yet. HiCoach can't tell what one was for, and who
    # pays for one that wasn't for the enquiry isn't decided (M177). Raises Admin::Refused when there is none, or Unavailable
    # when Airwallex can't be asked.
    def refunds_to_record(by:)
      dispute = enquiry_to_record(by)
      from_web_app(Payments.gateway.refunds_of(dispute.card_payment.intent_id), dispute)
    end

    # Staff say which of them were for the enquiry (Airwallex's ids). Those come off the coach as if the bank had taken the
    # money, once. Raises as refunds_to_record does.
    def record_refund(refund_ids, by:)
      dispute = enquiry_to_record(by)
      made = Payments.gateway.refunds_of(dispute.card_payment.intent_id)
      by_hand = RefundedByHand.cents(dispute.card_payment)
      CoachLock.with(dispute.coach_profile) do
        dispute.reload
        raise Admin::Refused, NO_REFUND_TO_RECORD unless dispute.refund_to_record?

        chosen = from_web_app(made, dispute).select { refund_ids.include?(_1.refund.id) }
        raise Admin::Refused, "Tick each refund that was made for the bank's enquiry." if chosen.empty?

        cents = chosen.sum(&:amount_cents)
        dispute.update!(refunded_cents: dispute.refunded_cents + cents,
                        recorded_refunds: (dispute.refunds_recorded + [ [ @now, cents ] ]).map { |at, part| { at: at.iso8601(6), cents: part } },
                        recorded_refund_ids: dispute.recorded_refund_ids + chosen.map { _1.refund.id },
                        stood_in_cents: dispute.stood_in_cents + stands_in(dispute.card_payment, cents, by_hand),
                        refund_recorded_by: by, refund_recorded_at: @now, no_refund_by: nil, no_refund_at: nil)
        payment, coach = dispute.card_payment, dispute.coach_profile
        moved = settle_all(payment, coach, first: dispute)
        CreditGivenBack.settle(payment, now: @now)
        tell_moved(moved, payment, coach)
      end
      dispute.reload
    end

    # Staff looked at Airwallex and no refund, or no other one, is made for the enquiry: it doesn't wait for staff
    # any more (CardDispute.refund_waiting), nor does a removed coach's last payout wait for it. One that is made after all can
    # still be recorded, and staff are then asked again whether that was all.
    def no_refund(by:)
      raise Admin::Refused, "Only staff named to approve payouts can say that." unless StaffMember.approves_payouts?(by)

      dispute = CardDispute.find_by!(airwallex_id: @airwallex_id)
      dispute.with_lock do
        raise Admin::Refused, NO_REFUND_TO_RECORD unless dispute.refund_awaited?

        dispute.update!(no_refund_by: by, no_refund_at: @now)
      end
    end

    private

    def enquiry_to_record(by)
      raise Admin::Refused, "Only staff named to approve payouts can record a refund." unless StaffMember.approves_payouts?(by)

      dispute = call
      raise Admin::Refused, NO_REFUND_TO_RECORD unless dispute&.refund_to_record?
      if (why = self.class.not_yet(dispute)) then raise Admin::Refused, why end

      look_for_own(dispute.card_payment)
      dispute.reload
    end

    # HiCoach's own refund that reads failed can have been made, and its answer lost. The student then has both, so the one
    # recorded stands in for nothing. Airwallex's list can be half an hour late with it (SendRefund.by_hand!).
    def look_for_own(payment)
      payment.card_refunds.waiting_for_staff.each do |refund|
        from = refund.updated_at + SHOWS_WITHIN
        if refund.airwallex_id.nil? && from > @now
          raise Admin::Refused, "Airwallex may still have made HiCoach's own refund of #{Copy.money(refund.amount_cents)}. Try again from #{Copy.time(from)}: HiCoach asks Airwallex again then."
        end

        SendRefund.new(refund).look_for_it
      end
    end

    # by_hand: all that went back at Airwallex without HiCoach. What of it staff knew of when they decided the refund that
    # failed can't stand in for that one.
    def stands_in(payment, cents, by_hand)
      since = by_hand - payment.subject&.disagreement&.by_hand_cents.to_i - payment.card_disputes.sum(&:stood_in_cents)
      [ self.class.to_stand_in_for(payment), since, cents ].min.clamp(0..)
    end

    # Since the enquiry came by Airwallex's own time (@made_at, whole seconds, as the refunds' times are): HiCoach can hear of
    # it later, when staff have refunded it already. When Airwallex doesn't say, since HiCoach heard of it (opened_at).
    def from_web_app(made, dispute)
      payment = dispute.card_payment
      # Until it is known whether that one went through, nobody knows if another stands in for it.
      raise Admin::Refused, "HiCoach's own refund of this payment is still under way. Try again once it has gone through or failed." if payment.card_refunds.under_way.any?

      known = payment.card_refunds.pluck(:request_id, :airwallex_id, :earlier_ids).flatten.compact + CardDispute.where(card_payment: payment).pluck(:recorded_refund_ids).flatten +
              said_who_pays(payment)
      since = [ @made_at&.floor, dispute.opened_at ].compact.min
      found = made.select { _1.made_at && _1.made_at >= since && !known.include?(_1.request_id) && !known.include?(_1.refund.id) }
      done = found.select { _1.refund.status == "done" }
      done.presence || raise(Admin::Refused, why_not_recorded(found, dispute))
    end

    # The refunds staff said who pays for when they decided the disagreement about the lesson (Disagreements::Decide).
    def said_who_pays(payment) = payment.subject&.disagreement&.by_hand_refund_ids.to_a

    def why_not_recorded(found, dispute)
      if found.any? { _1.refund.status == "sent" } then "Airwallex is still sending this refund. Try again once Airwallex shows it as accepted."
      elsif dispute.refunded_cents.positive? then "#{Copy.money(dispute.refunded_cents)} is recorded already, and HiCoach finds no other refund of this payment at Airwallex."
      elsif said_who_pays(dispute.card_payment).any?
        decided = dispute.card_payment.subject.disagreement
        "#{Copy.money(decided.by_hand_cents)} went back at Airwallex, and staff said who pays it when they decided the disagreement about this #{decided.noun}. " \
          "It isn't recorded again, and HiCoach finds no other refund."
      # Whether Airwallex lists the refunds made in its web app isn't known yet, so this never says that there is none.
      else "HiCoach finds no refund of this payment at Airwallex since the enquiry came, so nothing is recorded. Look in Airwallex's web app. " \
           "If the refund is there, don't make it again: tell Joshua. If it isn't, make it there and press \"Record the refund\" again."
      end
    end

    # The payment's disputes, those that give back first: that can leave more for another to take. Then this one.
    # { CardDispute => the cents that moved }.
    def settle_all(payment, coach, first: nil)
      # Read before this one was written (parts).
      payment.card_disputes.reset
      parts = self.class.parts(payment)
      disputes = payment.card_disputes.sort_by { |each| [ parts.fetch(each).coach < each.taken_cents ? 0 : 1, each == first ? 0 : 1, each.opened_at ] }
      disputes.to_h { [ _1, settle(_1, payment, coach) ] }
    end

    # What was listed again is HiCoach's to give, so what another dispute took can come from that.
    def settle_more(moved, payment, coach)
      settle_all(payment.reload, coach).each { |each, change| moved[each] = moved.fetch(each, 0) + change } if @came_back.positive?
    end

    def tell_moved(moved, payment, coach)
      moved = moved.reject { |_, change| change.zero? }
      smaller = self.class.recover(coach, @now) if moved.values.any?(&:negative?)
      # Withdrawals made smaller are said once, in the last notice of money that came off.
      last_taken = moved.keys.reverse.find { moved[_1].negative? }
      # What one gives back and another takes at once changes nothing for the coach.
      moved.each { |each, change| tell(each, payment, coach, change, (smaller if each == last_taken)) } unless moved.values.sum.zero?
    end

    # Read afresh. A credit's purchase can be gone by now: record says so.
    def bank_has(paid) = self.class.bank_has(paid.class.find_by(id: paid.id))

    # A dispute can still be won after it was lost. Staff have settled the money by then, so what the bank gives back of it
    # would be on no list. had, has: what the bank had, and has now (bank_has). because: when it isn't that the bank gave it back.
    def list_again(had, has, because: nil)
      @came_back = had.sum do |each, cents|
        back = cents - has.fetch(each, 0)
        next 0 unless back.positive? && each.lock!.settled_at

        each.list_again(cents, because)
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
      @made_at = found.made_at
      dispute = CardDispute.find_or_initialize_by(airwallex_id: found.id)
      accepted = dispute.enquiry_accepted? || (found.stage == "RFI" && found.status == "ACCEPTED")
      before = dispute.new_record? && paid.is_a?(CardPayment) ? CardDispute.where(card_payment: paid).select(&:money_taken?).map(&:airwallex_id) : dispute.taken_before_ids
      enquired = found.stage == "RFI" && found.status == "ACCEPTED" ? amount(found, paid) : dispute.enquired_cents
      dispute.update!(enquiry_accepted: accepted, enquired_cents: enquired, taken_before_ids: before, card_payment: (paid if paid.is_a?(CardPayment)), package_purchase: (paid if paid.is_a?(PackagePurchase)),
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

    # Whether the coach has read of this dispute while it was open, so "goes back if the dispute is won". Not said once
    # HiCoach refunded it.
    def told_it_may_come_back?
      before = CardDispute.find_by(airwallex_id: @airwallex_id)
      before.present? && !before.over? && before.money_taken? && before.off_coach? && before.refunded_cents.zero?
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

    # Makes the wallet's entries for this dispute add up to what it takes now. Returns the cents that moved, below zero when
    # they came off.
    # Not for money taken early that has earned the coach nothing: a later message about the dispute finds it if it has.
    def settle(dispute, payment, coach)
      return 0 if self.class.unearned?(dispute)

      change = -[ self.class.parts(payment).fetch(dispute).coach, left_to_take(dispute, payment) ].min - dispute.coach_earnings.sum(:amount_cents)
      return 0 if change.zero?

      CoachEarning.create!(coach_profile: coach, lesson: payment.lesson, group_class_place: payment.group_class_place,
                           card_dispute: dispute, earned_at: @now,
                           source: change.negative? ? "chargeback" : "chargeback_returned", amount_cents: change)
      change
    end

    # smaller: the withdrawals it made smaller (recover).
    def tell(dispute, payment, coach, change, smaller)
      Notify.record(user: coach.user, kind: change.negative? ? "lesson_charge_disputed" : "lesson_dispute_returned", lesson: payment.lesson,
                    data: lesson_data(payment, change.abs).merge({ over: dispute.over? || dispute.refunded_cents.positive?, refunded: dispute.refunded_by_hicoach?,
                                                                  covered: (true if change.positive? && dispute.money_taken?), withdrawals: smaller.presence }.compact))
    end

    # What of the charge the coach hasn't given back yet, for a refund or another dispute. A refund came off the wallet
    # when it was decided (Disagreements::GiveBack), so one that failed counts too, and so does one made at Airwallex by hand
    # that staff said the coach pays; one HiCoach paid didn't. What nobody earned of money taken early (LeftOverPayment) is
    # never the coach's to give back. What HiCoach made up to the coach of
    # a refund that was too much is with the coach again (Disagreements::MakeUp).
    def left_to_take(dispute, payment)
      others = CoachEarning.where(card_dispute: payment.card_disputes.where.not(id: dispute.id)).sum(:amount_cents)
      [ payment.earned_from_cents - self.class.coach_gave_back(payment) + self.class.made_up(payment) + others, 0 ].max
    end
  end
end
