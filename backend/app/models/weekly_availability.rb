class WeeklyAvailability < ApplicationRecord
  MINUTES_IN_DAY = 24 * 60

  belongs_to :coach_profile

  validates :weekday, inclusion: { in: 1..7 }
  validates :start_minute, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: MINUTES_IN_DAY }
  validates :end_minute, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MINUTES_IN_DAY }
  validate :ends_after_start

  private

  def ends_after_start
    return unless start_minute.is_a?(Integer) && end_minute.is_a?(Integer)
    errors.add(:end_minute, "must be after the start") if end_minute <= start_minute
  end
end
