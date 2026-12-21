# One login's use of a promo code (spec, "Promo codes", rules 13 and 14): counted when the request is sent,
# given back (given_back_at) when the request is declined or lapses or the lesson is cancelled free.
class PromoCodeUse < ApplicationRecord
  belongs_to :promo_code
  belongs_to :user
  # What it was booked for: a lesson, or a weekly lesson. Neither yet for a package (piece 14).
  belongs_to :lesson, optional: true
  belongs_to :recurring_series, optional: true

  scope :counted, -> { where(given_back_at: nil) }
end
