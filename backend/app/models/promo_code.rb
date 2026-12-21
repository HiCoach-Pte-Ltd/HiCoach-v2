# A promo code (spec, "Promo codes"): a coach's own, or HiCoach's when it has no coach. Made and stopped only
# by PromoCodes; whether a typed code can be used is PromoCodes::Find's.
class PromoCode < ApplicationRecord
  belongs_to :coach_profile, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  has_many :uses, class_name: "PromoCodeUse", dependent: :restrict_with_exception

  scope :hicoach, -> { where(coach_profile_id: nil) }
  # Can still be typed on that Singapore day: not stopped, and not past its last day.
  scope :running, ->(today) { where(stopped_at: nil).where("ends_on IS NULL OR ends_on >= ?", today) }

  def hicoach? = coach_profile_id.nil?
  def stopped? = stopped_at.present?

  # "50% off" or "S$10 off".
  def discount_words = percent_off ? "#{percent_off}% off" : "#{Copy.money(amount_off_cents)} off"
end
