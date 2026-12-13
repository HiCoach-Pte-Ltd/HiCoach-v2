# A time a person is busy in their calendar, from the connection it was read from (Google's, or the
# times an iPhone sent). Only the times. The database removes it with its connection.
class CalendarBusyBlock < ApplicationRecord
  belongs_to :calendar_connection
  belongs_to :user, default: -> { calendar_connection&.user }

  validates :starts_at, :ends_at, presence: true
  validate :ends_after_start

  private

  def ends_after_start
    return if starts_at.blank? || ends_at.blank?
    errors.add(:ends_at, "must be after the start") if ends_at <= starts_at
  end
end
