# A week a series change names before it is sent (one taken at the new time): skip it, or move it
# to another time. Keyed by the week's usual start.
class RescheduleRequestWeek < ApplicationRecord
  CHOICES = %w[skip move].freeze

  belongs_to :reschedule_request

  validates :usual_starts_at, presence: true, uniqueness: { scope: :reschedule_request_id }
  validates :choice, inclusion: { in: CHOICES }
  validate :times_match_choice

  private

  def times_match_choice
    if choice == "move"
      return errors.add(:new_starts_at, "is needed to move a week") if new_starts_at.blank? || new_ends_at.blank?
      errors.add(:new_ends_at, "must be after the new start") unless new_ends_at > new_starts_at
    elsif new_starts_at.present? || new_ends_at.present?
      errors.add(:new_starts_at, "is only for a moved week")
    end
  end
end
