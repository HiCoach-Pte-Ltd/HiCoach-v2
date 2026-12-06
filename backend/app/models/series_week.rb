# One week of a series that is not at its usual time: skipped, or moved to its own time.
# Keyed by the week's usual start (before any period change), one per series week.
class SeriesWeek < ApplicationRecord
  STATUSES = %w[skipped moved].freeze
  # coach: the coach skipped the week from the series.
  REASONS = %w[holiday student_holiday taken coach_choice coach].freeze

  belongs_to :recurring_series
  belongs_to :lesson, optional: true          # the lesson cancelled or created for this week
  belongs_to :coach_holiday, optional: true

  validates :usual_starts_at, presence: true, uniqueness: { scope: :recurring_series_id }
  validates :status, inclusion: { in: STATUSES }
  validates :reason, inclusion: { in: REASONS }
  validate :times_match_status

  private

  def times_match_status
    if status == "moved"
      return errors.add(:starts_at, "is needed for a moved week") if starts_at.blank? || ends_at.blank?
      errors.add(:ends_at, "must be after the start") unless ends_at > starts_at
    elsif starts_at.present? || ends_at.present?
      errors.add(:starts_at, "is only for a moved week")
    end
  end
end
