# Money Airwallex took from a student's card that paid for nothing, or not all of it.
#
# - The distance charge in money taken before a lesson (Payments::TakenEarly) when no trip was made and none is due, or
#   for an earlier place, when the place was changed since. It isn't owed, so it goes back to the card (card_refund;
#   Joshua, M126), unless the student's bank is already dealing with the payment: it could then go back twice.
# - A payment that was only to be held, for a place in a group class. It goes back to the card once the place has
#   nothing to pay (card_refund; Payments::PlaceMoneyBack; Joshua, M127). So does money for a place that HiCoach first
#   heard of with its dispute.
# - A payment HiCoach charged without hearing back, for a lesson that had nothing to pay by then (Payments::ReleaseHold).
#   It goes back to the card too (card_refund; Payments::PlaceMoneyBack; M240).
#
# The rest is for staff to settle by hand (the admin panel's Unpaid page).
#
# - What such money was more than the lesson, made shorter while the student was paying, costs.
# - What such money and the card's rest of the lesson, made longer meanwhile, come to more than it costs.
# - What Airwallex took of the money held for a lesson, before HiCoach asked for its price, more than that price
#   (Payments::Charge#more_taken).
# - What was taken for a lesson that is owed for, more than is owed by then (Payments::Sync). A class's goes back to the card.
# - A payment for something paid meanwhile (Payments::Sync).
#
# why: the reason, as staff read it. settled_at says staff have dealt with it, which moves no money.
# taken_at: when the card paid, for money that was kept for a lesson or a place first (CardPayment#taken_early_at).
#
# by_hand_cents, by_hand_at: what staff had given the student of it, and when, by the time the bank's part of it came back
# (list_again). Only the rest is still to settle.
class LeftOverPayment < ApplicationRecord
  DISTANCE = "the distance charge: no trip was made, so nobody has earned it".freeze
  OTHER_PLACE = "the distance charge for an earlier place: the lesson's place was changed since".freeze
  CHANGED = "the lesson costs less than was taken: it was changed while the student was paying".freeze
  ALL_HELD = "all that was held was taken, and the lesson cost less".freeze
  ONLY_HELD = "nothing was owed for it: the money was only to be held".freeze
  # HiCoach first heard that it was taken when the student's bank already had it, and the lesson or class was owed for.
  DISPUTED = "the student disputes it with their bank".freeze
  # A charge took it and its answer was lost; then a report that the coach didn't show up was accepted, say.
  ASKED_FOR = "HiCoach charged it, but the bank's answer was lost, and by the time HiCoach knew there was nothing to pay".freeze
  IN_TWO = "the lesson was changed while the student was paying, and its two payments come to more than it costs".freeze
  OWED_LESS = "less was owed for the lesson than was taken: it was changed or called off, or credit paid part of it, while the student was paying".freeze

  # From when the money came on staff's list, or the bank first asked if that was later: card schemes give a cardholder
  # about this long to dispute a payment.
  NO_END_AFTER = 120.days

  # Those that are a distance charge.
  DISTANCES = [ DISTANCE, OTHER_PLACE ].freeze

  belongs_to :card_payment
  belongs_to :card_refund, optional: true
  belongs_to :settled_by, class_name: "User", optional: true

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :why, presence: true

  # Those staff are to settle.
  scope :open, -> { where(settled_at: nil, card_refund_id: nil) }

  # Money taken at an approval for a lesson or a place that it couldn't pay for: its payment stays as it was, waiting for
  # the bank. For a place in a class still ahead it pays instead (Payments::TakenEarly.keeps?).
  def self.taken_for(subject) = joins(:card_payment).merge(CardPayment.about(subject).where(status: %w[starting needs_action])).first

  # Safe to call again: a payment has one, and the first stands. Call it with the payment locked. CardRefundsJob sends
  # what goes back, within 10 minutes.
  def self.record(payment, cents, why)
    return unless cents.positive?

    find_or_create_by!(card_payment: payment) do |left|
      left.assign_attributes(amount_cents: cents, why: why, taken_at: payment.taken_early_at)
      left.card_refund = payment.card_refunds.create!(amount_cents: cents) if goes_back?(payment, why)
    end
  end

  def self.goes_back?(payment, why) = DISTANCES.include?(why) && Payments::Chargeback.disputes_of(payment).all?(&:returned?)

  # Why cents of money taken before the lesson are left over. in_two: it was booked, came to cost more, and
  # the card pays the rest. held: it was held first, and HiCoach never asked for so much.
  def self.why(payment, lesson, cents, in_two: false, held: false)
    was = payment.surcharge_cents
    if in_two then IN_TWO
    elsif was && was != lesson.surcharge_cents && cents <= was then OTHER_PLACE
    elsif lesson.status != "completed" && cents <= lesson.surcharge_cents then DISTANCE
    else held ? ALL_HELD : CHANGED
    end
  end

  def settled? = settled_at.present?

  # Whether the card can have paid on an earlier day than HiCoach heard of it: Airwallex's message was lost, say.
  def taken_day_unknown? = taken_at.nil? && card_payment.created_at.to_date != created_at.to_date

  # Whether Payments::PlaceMoneyBack can send it back by itself. A lesson's disputed money is for staff to settle.
  def goes_back_by_itself? = [ ONLY_HELD, ASKED_FOR ].include?(why) || (why == DISPUTED && card_payment.group_class_place_id.present?)

  # Whether staff have settled it, or a part before the bank's came back (list_again): it then pays for nothing by itself.
  def given_by_hand? = settled? || by_hand_cents.positive?

  # What the student's bank took back of it (Payments::Chargeback).
  def bank_took_cents = @bank_took_cents ||= [ card_payment.card_disputes.sum { Payments::Chargeback.from_held_cents(_1) }, amount_cents ].min

  # What of it was refunded for the bank's enquiry (M250).
  def enquiry_took_cents = @enquiry_took_cents ||= [ Payments::Chargeback.enquiries_from_held(card_payment), amount_cents ].min

  def gone_cents = bank_took_cents + enquiry_took_cents

  # Why staff don't give all of it to the student; nil when they do.
  def gone_note
    went = [ ("The bank took #{Copy.money(bank_took_cents)} of it back" if bank_took_cents.positive?),
             ("HiCoach refunded #{Copy.money(enquiry_took_cents)} of it for the bank's enquiry" if enquiry_took_cents.positive?) ].compact
    "#{went.join(", and ")}: don't give that to the student again" if went.any?
  end

  # What is still the student's, and staff's to settle.
  def still_cents = amount_cents - by_hand_cents

  # What of it HiCoach hadn't given back at that time (Payments::Chargeback).
  def held_at(time)
    if settled_at && settled_at < time then 0
    else by_hand_at && by_hand_at < time ? still_cents : amount_cents
    end
  end

  # Settled while the bank had some of it, so staff gave the student only the rest. That came back: it is the student's.
  # had: what the bank had.
  def list_again(had, _because = nil) = update!(by_hand_cents: amount_cents - had, by_hand_at: settled_at, settled_at: nil, settled_by: nil)

  # Staff marked it settled by mistake, on the wrong line say: it is on the list again, and goes back to the card or pays
  # what is owed as if it had never been marked. The payment is locked first, as a dispute and PlaceMoneyBack lock it,
  # and then what is owed, as staff who mark it paid do (Payments::Unpaid.mark_paid).
  def unsettle
    card_payment.with_lock do
      lock!
      card_payment.subject.unpaid_charge&.lock!
      raise Admin::Refused, "This isn't settled any more." unless settled?
      if (why_not = why_not_take_back)
        raise Admin::Refused, why_not
      end

      update!(settled_at: nil, settled_by: nil)
    end
  end

  # Why "Settled" can't be taken back, for staff. What came off the coach for a dispute was worked out with this money as
  # given back. And what is marked as paid to HiCoach can be this very money: it would go to the card as well.
  def why_not_take_back
    name = card_payment.payer.name
    if card_payment.card_disputes.any? then "#{name}'s bank has asked about this payment, so \"Settled\" can't be taken back here. Tell Joshua."
    elsif card_payment.subject.unpaid_charge&.paid_to == "hicoach"
      "What #{name} owed for this #{card_payment.noun} is marked as paid to HiCoach, so \"Settled\" can't be taken back here. Tell Joshua."
    end
  end

  # Staff have dealt with it by hand. False, and nothing is marked, when it goes back to the card by itself.
  # cents: what the page said is to settle. More or less than that by now is refused.
  def settle(by:, cents: nil)
    with_lock do
      next false if card_refund_id
      if cents && cents != still_cents && !settled?
        raise Admin::Refused, "Nothing was done: this money changed after you opened the page. #{Copy.money(still_cents)} is to settle now, not #{Copy.money(cents)}."
      end

      update!(settled_at: Time.current, settled_by: by) unless settled?
      true
    end
  end

  # Of a payment that goes back by itself, and that the student's bank is dealing with or took back: what staff read in place of
  # why. Nil for any other.
  def bank_note
    return unless goes_back_by_itself?

    taken = card_payment.card_disputes.select(&:money_taken?).sum(&:amount_cents)
    name = Copy.first_name(card_payment.payer.name)
    if why_not_settle
      "#{name} disputed this payment with the bank (see Disputes). Wait until the dispute is over: if HiCoach wins, the money can still go back to the card by itself"
    elsif taken >= still_cents then "The bank gave #{name} #{Copy.money(taken)} of this payment back (see Disputes), so nothing is left to give back. Mark it settled"
    elsif taken.positive?
      "The bank gave #{name} #{Copy.money(taken)} of this payment back (see Disputes). #{Copy.money(still_cents - taken)} is still #{name}'s, so settle that by hand"
    elsif card_payment.with_the_bank? && card_payment.card_disputes.any?(&:over?)
      "HiCoach accepted #{name}'s dispute of this payment (see Disputes). Check at Airwallex that the money went back, then mark it settled"
    end
  end

  # Why staff can't mark it settled now, as they read it; nil when they can. While the student's bank is deciding, the money
  # can still pay what is owed (Payments::Sync), and what was settled is taken for money that nobody earned. An enquiry
  # Airwallex may never end stops it for NO_END_AFTER only, and not at all once another dispute of the money is lost.
  def why_not_settle
    open = card_payment.card_disputes.reject(&:over?)
    return if open.empty?

    says = "The bank is still deciding about this #{Copy.money(still_cents)}. Settle it once the dispute is over"
    return "#{says}." unless open.all?(&:may_never_end?)

    return if card_payment.card_disputes.any?(&:money_taken?)
    from = ([ created_at, *open.map(&:opened_at) ].max + NO_END_AFTER).in_time_zone.to_date
    "#{says}, or from #{Copy.day_year(from)} if Airwallex hasn't said by then how it ended." if Date.current < from
  end
end
