# A hold on a student's saved card for one lesson (spec, "Charging and credits"): placed 6 days
# before the lesson, or when the student confirms a nearer one, for the part credits don't cover.
#
# - starting: about to be asked of Airwallex, or asked with no answer yet (tried again later).
# - held: the money is set aside on the card and not taken.
# - needs_action: the bank wants the student to approve it (3-D Secure) before it holds.
# - failed: the card was declined; failure_code is Airwallex's word for why.
# - released: the hold was let go and nothing was taken.
# - charged: the money was taken (the charge is the next piece of slice 4).
class CardPayment < ApplicationRecord
  STATUSES = %w[starting held needs_action failed released charged].freeze
  OPEN_STATUSES = %w[starting held needs_action].freeze

  belongs_to :lesson
  belongs_to :payer, class_name: "User"
  belongs_to :payment_card
  has_many :card_disputes, dependent: :destroy
  has_many :card_refunds, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }

  scope :open, -> { where(status: OPEN_STATUSES) }

  def held? = status == "held"

  # What HiCoach sent back to the card after a disagreement; one that failed is still to be sent again.
  def refunded_cents = card_refunds.sum(&:amount_cents)
end
