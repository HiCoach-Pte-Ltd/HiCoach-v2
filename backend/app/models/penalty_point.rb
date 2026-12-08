# A coach's penalty point: one per lesson or group class, for cancelling it (or setting a holiday
# over it) less than 24 hours before it starts. A class follows the lesson rules (spec, "Leaving
# and cancelling a class", 8 Dec 2026): one point for the class, however many students are in it.
# Hiding from search at 5 points and the 14-day reset are worked out from these rows by the search
# slice.
class PenaltyPoint < ApplicationRecord
  REASONS = %w[cancelled_within_24_hours holiday_within_24_hours].freeze

  belongs_to :coach_profile
  belongs_to :lesson, optional: true
  belongs_to :group_class, optional: true

  before_validation { self.given_at ||= Time.current }

  validates :reason, inclusion: { in: REASONS }
  validates :lesson_id, :group_class_id, uniqueness: true, allow_nil: true
  validate :for_a_lesson_or_a_class

  private

  def for_a_lesson_or_a_class
    errors.add(:base, "is for a lesson or for a class") unless lesson_id.present? ^ group_class_id.present?
  end
end
