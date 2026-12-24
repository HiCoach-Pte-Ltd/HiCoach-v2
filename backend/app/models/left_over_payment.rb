# Money Airwallex took from a student's card that paid for nothing, or not all of it, for staff to settle by hand (the
# admin panel's Unpaid page): what is done with it isn't decided (docs/decisions-to-check.md, M126 and M127).
#
# - The distance charge in money taken before a lesson (Payments::TakenEarly) when no trip was made and none is due.
# - What such money was more than the lesson, made shorter while the student was paying, costs.
# - The distance charge in it for an earlier place, when the place was changed since.
# - What such money and the card's rest of the lesson, made longer meanwhile, come to more than it costs.
# - What was taken for a lesson or a class that is owed for, more than is owed by then (Payments::Sync).
# - A payment that was only to be held, for a place in a group class; or one for something paid meanwhile (Payments::Sync).
#
# why: the reason, as staff read it. Nothing here moves money: settled_at says staff have dealt with it.
#
# by_hand_cents, by_hand_at: what staff had given the student of it, and when, by the time the bank's part of it came back
# (list_again). Only the rest is still to settle.
class LeftOverPayment < ApplicationRecord
  DISTANCE = "the distance charge: no trip was made, so nobody has earned it".freeze
  OTHER_PLACE = "the distance charge for an earlier place: the lesson's place was changed since".freeze
  CHANGED = "the lesson costs less than was taken: it was changed while the student was paying".freeze
  # A class's price falls as more come, and the approval was for the most the place could cost.
  CLASS_COST_LESS = "the class cost less than was taken: the approval was for the most the place could cost".freeze
  IN_TWO = "the lesson was changed while the student was paying, and its two payments come to more than it costs".freeze
  ONLY_HELD = "nothing was owed for it: the money was only to be held".freeze
  OWED_LESS = "less was owed for the lesson than was taken: it was changed or called off, or credit paid part of it, while the student was paying".freeze

  # From when the money came on staff's list, or the bank first asked if that was later: card schemes give a cardholder
  # about this long to dispute a payment.
  NO_END_AFTER = 120.days

  # Those that are a distance charge.
  DISTANCES = [ DISTANCE, OTHER_PLACE ].freeze

  belongs_to :card_payment
  belongs_to :settled_by, class_name: "User", optional: true

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :why, presence: true

  scope :open, -> { where(settled_at: nil) }

  # Money taken at an approval for a lesson or a place that it couldn't pay for: its payment stays as it was, waiting for
  # the bank. For a place in a class still ahead it pays instead (Payments::TakenEarly.keeps?).
  def self.taken_for(subject) = joins(:card_payment).merge(CardPayment.about(subject).where(status: %w[starting needs_action])).first

  # Safe to call again: a payment has one, and the first stands. Call it with the payment locked.
  def self.record(payment, cents, why)
    find_or_create_by!(card_payment: payment) { _1.assign_attributes(amount_cents: cents, why: why) } if cents.positive?
  end

  # Why cents of money taken before the lesson are left over. in_two: it was booked, came to cost more, and
  # the card pays the rest.
  def self.why(payment, lesson, cents, in_two: false)
    was = payment.surcharge_cents
    if in_two then IN_TWO
    elsif was && was != lesson.surcharge_cents && cents <= was then OTHER_PLACE
    else lesson.status != "completed" && cents <= lesson.surcharge_cents ? DISTANCE : CHANGED
    end
  end

  def settled? = settled_at.present?

  # Whether staff have settled it, or a part before the bank's came back (list_again): it then pays for nothing by itself.
  def given_by_hand? = settled? || by_hand_cents.positive?

  # What the student's bank took back of it (Payments::Chargeback).
  def bank_took_cents = @bank_took_cents ||= [ card_payment.card_disputes.sum { Payments::Chargeback.from_held_cents(_1) }, amount_cents ].min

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
  def list_again(had) = update!(by_hand_cents: amount_cents - had, by_hand_at: settled_at, settled_at: nil, settled_by: nil)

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
