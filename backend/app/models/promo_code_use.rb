# One login's use of a promo code (spec, "Promo codes", rules 13 and 14): counted when the request is sent,
# given back (given_back_at) when the request is declined or lapses or the lesson is cancelled free.
class PromoCodeUse < ApplicationRecord
  belongs_to :promo_code
  belongs_to :user

  scope :counted, -> { where(given_back_at: nil) }
end
