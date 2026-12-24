# A saved card. Airwallex keeps the card itself; this row is what HiCoach may show (brand, last 4
# digits, expiry) and the consent to charge it later. One active card per login. A card stops being
# active when the login saves another (replaced), or when Airwallex says its permission has ended
# (disabled: Payments::Webhook); replaced_at is when, for both.
class PaymentCard < ApplicationRecord
  STATUSES = %w[active replaced disabled].freeze
  BRANDS = { "visa" => "Visa", "mastercard" => "Mastercard", "american express" => "American Express",
             "amex" => "American Express", "union pay" => "UnionPay", "unionpay" => "UnionPay", "jcb" => "JCB",
             "diners" => "Diners Club", "discover" => "Discover" }.freeze
  WALLETS = { "apple_pay" => "Apple Pay", "google_pay" => "Google Pay" }.freeze

  belongs_to :user

  validates :consent_id, presence: true, uniqueness: true
  validates :last4, format: { with: /\A\d{4}\z/ }
  validates :expiry_month, inclusion: { in: 1..12 }
  validates :expiry_year, numericality: { only_integer: true, greater_than: 2000 }
  validates :status, inclusion: { in: STATUSES }

  scope :active, -> { where(status: "active") }
  # Those whose permission may still be open at Airwallex: ending a replaced card's can have failed
  # (Payments::SaveCard). HiCoach never charges a replaced one.
  scope :permitted, -> { where(status: %w[active replaced]) }

  # "Visa ending 4242"; "Card ending 4242" for a brand HiCoach doesn't know. Through Apple Pay, "Apple Pay (Visa
  # ending 4242)": Apple gives the phone its own number for the card, so the digits can differ from the ones printed.
  # Google Pay's reads the same way, for the same reason.
  def label
    card = "#{BRANDS.fetch(brand.to_s.downcase, 'Card')} ending #{last4}"
    WALLETS[wallet] ? "#{WALLETS[wallet]} (#{card})" : card
  end

  # "12/30"
  def expiry_label = format("%02d/%02d", expiry_month, expiry_year % 100)

  # A card works until the end of its expiry month.
  def expired?(today) = Date.new(expiry_year, expiry_month, -1) < today

  # Came over from the old app (Import::V1::Cards), so nobody typed it in here.
  def moved_from_v1? = V1Import.exists?(v2_table: "payment_cards", v2_id: id)
end
