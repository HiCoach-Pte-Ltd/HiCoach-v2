# A package a coach offers: hours of one sport for one price (spec, "Lesson packages"). The credit a
# student gets by buying one is a CreditBatch; a change here never reaches credit already bought.
class Package < ApplicationRecord
  PAYOUTS = %w[per_lesson upfront].freeze
  STATUSES = %w[active paused deleted].freeze
  HOURS = (2..100)
  # The sizes offered first; the coach can type any other number in HOURS.
  HOURS_CHOICES = [ 5, 10, 20 ].freeze
  DEFAULT_EXPIRY_WEEKS = 52
  EXPIRY_WEEKS = (4..104)

  belongs_to :coach_profile
  belongs_to :sport
  has_many :package_links, dependent: :destroy
  has_many :package_purchases, dependent: :destroy

  validates :hours, numericality: { only_integer: true, in: HOURS }
  validates :price_cents, numericality: { only_integer: true, greater_than_or_equal_to: Fees::MINIMUM_CHARGE_CENTS }
  validates :expiry_weeks, numericality: { only_integer: true, in: EXPIRY_WEEKS }
  validates :payout, inclusion: { in: PAYOUTS }
  validates :status, inclusion: { in: STATUSES }
  validate :price_within_the_most_an_hour

  scope :kept, -> { where.not(status: "deleted") }

  # The most a package can cost: the most an hourly rate can be, for each of its hours.
  def self.max_price_cents(hours) = hours * CoachSport::MAX_RATE_CENTS

  def active? = status == "active"
  def paused? = status == "paused"
  def upfront? = payout == "upfront"

  private

  def price_within_the_most_an_hour
    return unless hours.is_a?(Integer) && price_cents.is_a?(Integer) && HOURS.cover?(hours)

    errors.add(:price_cents, "is more than S$1,000 an hour") if price_cents > self.class.max_price_cents(hours)
  end
end
