# One login's use of a promo code (spec, "Promo codes", rules 13 and 14): counted when the request is sent,
# given back (given_back_at) when the request is declined or lapses or the lesson is cancelled free. On a
# package it is counted when the payment starts and given back when that payment fails or is given up; a
# payment the bank wants to approve keeps it for the login's next try through the same link, for up to 2 days.
class PromoCodeUse < ApplicationRecord
  belongs_to :promo_code
  belongs_to :user
  # What it was used for: a lesson, a weekly lesson or a package purchase.
  belongs_to :lesson, optional: true
  belongs_to :recurring_series, optional: true
  belongs_to :package_purchase, optional: true

  scope :counted, -> { where(given_back_at: nil) }
end
