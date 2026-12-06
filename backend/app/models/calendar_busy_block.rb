class CalendarBusyBlock < ApplicationRecord
  belongs_to :user

  validates :starts_at, :ends_at, presence: true
  validate :ends_after_start

  private

  def ends_after_start
    return if starts_at.blank? || ends_at.blank?
    errors.add(:ends_at, "must be after the start") if ends_at <= starts_at
  end
end
