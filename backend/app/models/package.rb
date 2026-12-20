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
  # A package can be priced as a whole percentage off the coach's hourly rate times its hours (Joshua,
  # 20 Dec 2026). The price must still cover the package's fee, which a large discount may not.
  DISCOUNTS = (1..99)

  belongs_to :coach_profile
  belongs_to :sport
  has_many :package_links, dependent: :destroy
  has_many :package_purchases, dependent: :destroy

  validates :hours, numericality: { only_integer: true, in: HOURS }
  validates :price_cents, numericality: { only_integer: true }
  validates :expiry_weeks, numericality: { only_integer: true, in: EXPIRY_WEEKS }
  validates :payout, inclusion: { in: PAYOUTS }
  validates :status, inclusion: { in: STATUSES }
  validates :discount_percent, numericality: { only_integer: true, in: DISCOUNTS }, allow_nil: true
  validate :price_between_its_fee_and_the_most_an_hour

  scope :kept, -> { where.not(status: "deleted") }

  # The least a package can cost: its own fee, so the coach never loses money on a sale (Decided by
  # Joshua, 11 Dec 2026).
  def self.min_price_cents(hours) = Fees.package_minimum_cents(hours)

  # The most a package can cost: the most an hourly rate can be, for each of its hours.
  def self.max_price_cents(hours) = hours * CoachSport::MAX_RATE_CENTS

  # The hourly rate times the hours, less the discount, rounded up to the whole dollar (Joshua, 20 Dec
  # 2026: 15% off S$85 for 10 hours is S$723, not S$722.50).
  def self.discounted_price_cents(rate_cents, hours, percent)
    hundredths = rate_cents * hours * (100 - percent)
    -(-hundredths / 10_000) * 100
  end

  # The packages of this sport priced as a discount follow the coach's new rate (Joshua, 20 Dec 2026),
  # kept between their fee and the most an hour. Only later purchases see it: credit already bought is
  # its own CreditBatch, and a renewal at a higher price asks the student first (Packages::Renew).
  # Returns how many packages follow it.
  def self.follow_rate!(coach_sport)
    return 0 if coach_sport.hourly_rate_cents.nil?

    following = where(coach_profile_id: coach_sport.coach_profile_id, sport_id: coach_sport.sport_id)
                .kept.where.not(discount_percent: nil).to_a
    following.each do |package|
      cents = discounted_price_cents(coach_sport.hourly_rate_cents, package.hours, package.discount_percent)
      package.update!(price_cents: cents.clamp(min_price_cents(package.hours), max_price_cents(package.hours)))
    end
    following.size
  end

  def discounted? = !discount_percent.nil?

  def active? = status == "active"
  def paused? = status == "paused"
  def upfront? = payout == "upfront"

  private

  def price_between_its_fee_and_the_most_an_hour
    return unless hours.is_a?(Integer) && price_cents.is_a?(Integer) && HOURS.cover?(hours)

    errors.add(:price_cents, "is less than the package's fee") if price_cents < self.class.min_price_cents(hours)
    errors.add(:price_cents, "is more than S$1,000 an hour") if price_cents > self.class.max_price_cents(hours)
  end
end
