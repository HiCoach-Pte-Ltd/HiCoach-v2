# Money going back to the card a lesson was paid with, because HiCoach decided a disagreement for
# the student (Disagreements::GiveBack), or to the card a month of a weekly class was paid with,
# because the coach cancelled a class of it and no later month is left to take it off
# (GroupClasses::Subscriptions), or to the card a package was paid with, because its coach was
# removed with some of its credit unused (Packages::PayBack), or because HiCoach decided a disagreement about a lesson
# that credit had paid for, with a coach who has left (disagreement), or because part of the money paid for nothing
# (LeftOverPayment). Payments::SendRefund asks Airwallex for it.
#
# - starting: decided; Airwallex hasn't been heard to accept it yet.
# - sent: Airwallex has it (airwallex_status is its own word, RECEIVED).
# - done: the card's side accepted it. The student's bank can take some days to show it.
# - failed: it didn't go through; failure_reason is Airwallex's reason, or that the student disputed the payment with
#   their bank before it was sent. Staff send it again from the Disagreements page, or from the removed coach's page,
#   with a new request_id once Airwallex has had it. Or they settle it by hand and say so (settled_by, settled_at,
#   settled_note: what they checked at Airwallex; hicoach_paid_cents: how much of it the student got from HiCoach;
#   the bank's money covers the rest). It stays failed, since the card never got it from here, but is
#   never sent again and waits for nobody. Marking it moves no money.
# - dropped: it failed, and its money then paid for the lesson or place after all (Payments::StillHere). It is no refund any
#   more, so a payment's card_refunds leave it out; only the comparison with Airwallex's list (Payments::CompareBooks) reads it.
#
# by_hand_cents: how much of what went back at Airwallex without HiCoach this refund already takes into account
# (Payments::RefundedByHand). It isn't sent once Airwallex shows more.
class CardRefund < ApplicationRecord
  STATUSES = %w[starting sent done failed dropped].freeze

  # In the failure_reason of one that wasn't sent because money went back at Airwallex by hand (Payments::SendRefund).
  BACK_BY_HAND = "of this payment was given back at Airwallex by hand".freeze
  FOR_NOW = "for now, because money from this payment already went back another way".freeze

  belongs_to :card_payment, optional: true
  belongs_to :class_month, optional: true
  belongs_to :package_purchase, optional: true
  belongs_to :disagreement, optional: true
  belongs_to :settled_by, class_name: "User", optional: true
  has_one :lesson, through: :card_payment
  has_one :left_over_payment, dependent: :nullify

  validates :status, inclusion: { in: STATUSES }
  validate { errors.add(:base, "is for one payment") unless [ card_payment_id, class_month_id, package_purchase_id ].one?(&:present?) }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :request_id, presence: true, uniqueness: true

  before_validation { self.request_id ||= SecureRandom.uuid }
  # Kept when it is sent again: the try that failed still has to have come back (Payments::CompareBooks).
  before_save { self.failed_at = Time.current if will_save_change_to_status?(to: "failed") }
  # An earlier refund of the payment that staff gave back at Airwallex and marked as settled is known already.
  before_create { self.by_hand_cents = paid.card_refunds.settled_by_hand.maximum(:by_hand_cents).to_i if by_hand_cents.zero? }

  # Those Airwallex is still to be asked about.
  scope :under_way, -> { where(status: %w[starting sent]) }
  scope :failed, -> { where(status: "failed") }
  scope :waiting_for_staff, -> { failed.where(settled_at: nil) }
  # Those the payer hasn't got back yet, as far as HiCoach knows: under way, or waiting for staff.
  scope :unfinished, -> { where.not(status: %w[done dropped]).where(settled_at: nil) }
  scope :settled_by_hand, -> { where.not(settled_at: nil) }

  def failed? = status == "failed"
  # Airwallex said no, at once or later. Otherwise it failed here: a dispute, no answer, or money already given back by hand.
  REFUSED = "Airwallex wouldn't make the refund".freeze
  def refused? = failed? && (airwallex_id.present? || failure_reason.to_s.start_with?(REFUSED))
  def done? = status == "done"
  def under_way? = !failed? && !done?
  def settled_by_hand? = settled_at.present?

  # What of one that failed is said beside HiCoach's refund for the bank's enquiry: what that left of it, or what staff wrote
  # that HiCoach paid when that is more.
  def without_enquiry_cents
    failed? ? [ amount_cents - Payments::Chargeback.enquiry_paid_cents(self), hicoach_paid_cents.to_i ].max : amount_cents
  end

  # What of it HiCoach hadn't given back at that time (Payments::Chargeback): nothing once Airwallex has it.
  def held_at(time) = %w[starting failed].include?(status) && !(settled_at && settled_at < time) ? amount_cents : 0

  # Settled while the bank had some of it, so staff gave the student only the rest. That came back: it is the student's,
  # and waits for staff again. had: what the bank had. because: why it is the student's, when the bank didn't give it back.
  # shortcut: Airwallex's list has a first try that failed there with the whole amount, so the comparison (CompareBooks)
  # asks staff to look at that once; keep the first amount if that happens.
  def list_again(had, because = nil)
    why = "#{because || "#{Copy.money(had)} came back from the bank"} after staff had marked #{Copy.money(amount_cents)} as settled#{" (\"#{settled_note}\")" if settled_note}. " \
          "#{because ? "The bank's money covers less of it now. The rest" : 'It'} is the student's, unless they got it already"
    # shortcut: a distance charge's refund (LeftOverPayment) isn't split but gets smaller, because a second part would count as
    # what was earned. What staff had settled of it is then only in the reason; split it once more than one can be linked.
    return update!(amount_cents: had, settled_at: nil, settled_by: nil, settled_note: nil, hicoach_paid_cents: nil, failure_reason: why) if had == amount_cents || left_over_payment

    paid.card_refunds.create!(amount_cents: had, status: "failed", failure_reason: why, created_at: created_at)
    update!(amount_cents: amount_cents - had)
  end

  # What a class didn't cost of money taken early for a place in it (Payments::ClassCharge#leave), sent when the class ended, or
  # of money taken only after it (Payments::Sync#leave). The coach never had it. Not what staff gave back
  # since for the place (Disagreements::ClassGiveBack): that comes off the coach.
  def over_class_cost?
    place = card_payment&.group_class_place
    return false if place.nil? || left_over_payment

    decided = place.disagreement
    !(decided&.refunded? && created_at >= decided.decided_at)
  end

  def back_by_hand? = failed? && !settled_by_hand? && failure_reason.to_s.include?(BACK_BY_HAND)

  # Held only because the bank asks about the payment of a lesson, a class place or a class's month
  # (Payments::Chargeback.why_no_refund): it hasn't taken any money, and HiCoach hasn't refunded any for it.
  def waits_for_bank?
    return false if package_purchase_id || !(status == "starting" || failed?) || settled_by_hand? || back_by_hand?

    disputes = paid.card_disputes
    disputes.any? { !_1.over? } && disputes.none? { _1.money_taken? || _1.accepted_enquiry? || _1.refunded_cents.positive? }
  end

  # Not sent because the payer's bank has all they paid for the lesson or the class place, so none of it is still theirs. Only
  # for the payer and the coach: the child's other parent reads nothing about their bank.
  def bank_gave_all?
    return false unless failed? && !settled_by_hand? && !back_by_hand? && card_payment&.charged_cents

    card_payment.card_disputes.select(&:money_taken?).sum(&:amount_cents) >= card_payment.charged_cents
  end

  # Held for the bank (Payments::SendRefund::DISPUTED), which has finished and left the money the student's: staff can send it now.
  def due_after_bank?
    failed? && !settled_by_hand? && failure_reason == Payments::SendRefund::DISPUTED && Payments::Chargeback.why_no_refund(self).nil?
  end

  # Why these refunds of one payment didn't go, to follow "S$40", in the words the student and the coach read; nil when
  # none failed. to: "your card". for_payer: false for the payer's child's other parent, who reads nothing about their bank.
  def self.not_sent(refunds, to: nil, for_payer: true)
    failed, held = refunds.select(&:failed?), refunds.select(&:waits_for_bank?)
    waiting = failed.reject(&:settled_by_hand?)
    to &&= " to #{to}"
    if held.any? && (failed - held).empty? && !for_payer then "isn't sent#{to || ' back'} yet"
    elsif held.any? && (failed - held).empty? then "goes back#{to} once the bank has finished looking into this payment"
    elsif failed.empty? then nil
    elsif waiting.empty? then "was settled another way"
    elsif waiting.all?(&:back_by_hand?) then "isn't sent#{to} #{FOR_NOW}"
    else "couldn't be sent back#{to}"
    end
  end

  # What Airwallex's list can call each try that failed: its own id and the request_id it was asked for with.
  def failed_tries = earlier_ids.each_slice(2).to_a + (%w[failed dropped].include?(status) ? [ [ airwallex_id, request_id ] ] : [])

  # The payment at Airwallex the money goes back from.
  def intent_id = paid.intent_id
  def paid = card_payment || class_month || package_purchase

  # Where it goes back to: PayNow has no card.
  def goes_to = package_purchase&.paynow? ? "bank account" : "card"

  # Staff read "given back" only once it is: "standing" says how far it has come.
  def label = done? ? "Given back to the card" : "To go back to the card"

  # Where it stands, in the words staff read.
  def standing
    case status
    when "starting" then "not with Airwallex yet"
    when "sent" then "being sent by Airwallex"
    when "done" then "sent to the #{package_purchase&.paynow? ? "bank account it was paid from" : "card"}"
    else settled_by_hand? ? "didn't go through, settled by hand" : "didn't go through: #{failure_reason}"
    end
  end
end
