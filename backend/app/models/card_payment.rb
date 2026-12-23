# A hold on a student's saved card for one lesson (spec, "Charging and credits"): placed 6 days
# before the lesson, or when the student confirms a nearer one, for the part credits don't cover.
# Or for one student's place in a group class (spec, "Paying per class, the hold"): the most the
# place could cost is held, and the price for the number who came is charged.
#
# - starting: about to be asked of Airwallex, or asked with no answer yet (tried again later).
# - held: the money is set aside on the card and not taken.
# - needs_action: the bank wants the student to approve it (3-D Secure) before it holds.
# - failed: the card was declined; failure_code is Airwallex's word for why.
# - released: the hold was let go and nothing was taken.
# - charged: the money was taken, charged_cents of it. On one still held, charged_cents is what a charge asked for
#   without hearing back (Payments::Charge#taken_before?).
class CardPayment < ApplicationRecord
  include ForLessonOrClass

  STATUSES = %w[starting held needs_action failed released charged].freeze
  OPEN_STATUSES = %w[starting held needs_action].freeze

  belongs_to :payer, class_name: "User"
  belongs_to :payment_card
  has_many :card_disputes, dependent: :destroy
  has_many :card_refunds, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validate :for_one_thing

  scope :open, -> { where(status: OPEN_STATUSES) }

  def held? = status == "held"

  # Since when this card has been asked for this lesson or place, with nothing held yet. A payer already told since then
  # that the bank wants to approve it isn't told again when they open the approval page, which starts a payment afresh.
  # A new card, or a hold needed again after one was held, is told anew.
  def asked_since
    payments = subject.card_payments
    payments.where(payment_card_id: payment_card_id, held_at: nil)
            .where(created_at: payments.where.not(held_at: nil).maximum(:created_at)..).minimum(:created_at)
  end

  # What HiCoach sent back to the card after a disagreement. One that failed hasn't gone back: it is still to be sent again.
  def refunded_cents = card_refunds.reject(&:failed?).sum(&:amount_cents)
end
