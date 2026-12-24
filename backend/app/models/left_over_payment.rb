# Money Airwallex took from a student's card that paid for nothing, or not all of it.
#
# - The distance charge in money taken before a lesson (Payments::TakenEarly) when no trip was made and none is due, or
#   for an earlier place, when the place was changed since. It isn't owed, so it goes back to the card (card_refund;
#   Joshua, M126), unless the student's bank is already dealing with the payment: it could then go back twice.
#
# The rest is for staff to settle by hand (the admin panel's Unpaid page): what is done with it isn't decided
# (docs/decisions-to-check.md, M127).
#
# - What such money was more than the lesson, made shorter while the student was paying, costs.
# - What such money and the card's rest of the lesson, made longer meanwhile, come to more than it costs.
# - What was taken for a lesson or a class that is owed for, more than is owed by then (Payments::Sync).
# - A payment that was only to be held, for a place in a group class; or one for something paid meanwhile (Payments::Sync).
#
# why: the reason, as staff read it. settled_at says staff have dealt with it, which moves no money.
class LeftOverPayment < ApplicationRecord
  DISTANCE = "the distance charge: no trip was made, so nobody has earned it".freeze
  OTHER_PLACE = "the distance charge for an earlier place: the lesson's place was changed since".freeze
  CHANGED = "the lesson costs less than was taken: it was changed while the student was paying".freeze
  # A class's price falls as more come, and the approval was for the most the place could cost.
  CLASS_COST_LESS = "the class cost less than was taken: the approval was for the most the place could cost".freeze
  IN_TWO = "the lesson was changed while the student was paying, and its two payments come to more than it costs".freeze
  OWED_LESS = "less was owed for the lesson than was taken: it was changed or called off, or credit paid part of it, while the student was paying".freeze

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
  # the bank. For a place in a class still ahead, what it counts as isn't decided (spec, "Money taken early").
  def self.taken_for(subject) = joins(:card_payment).merge(CardPayment.about(subject).where(status: %w[starting needs_action])).first

  # Safe to call again: a payment has one, and the first stands. Call it with the payment locked. CardRefundsJob sends
  # what goes back, within 10 minutes.
  def self.record(payment, cents, why)
    return unless cents.positive?

    find_or_create_by!(card_payment: payment) do |left|
      left.assign_attributes(amount_cents: cents, why: why)
      left.card_refund = payment.card_refunds.create!(amount_cents: cents) if goes_back?(payment, why)
    end
  end

  def self.goes_back?(payment, why) = DISTANCES.include?(why) && Payments::Chargeback.disputes_of(payment).all?(&:returned?)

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
end
