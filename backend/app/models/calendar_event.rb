# A lesson or group class HiCoach wrote into the coach's "HiCoach" calendar at Google. written is
# the event as HiCoach last wrote it: summary, location, description, starts_at and ends_at.
class CalendarEvent < ApplicationRecord
  RECORD_TYPES = %w[Lesson GroupClass].freeze

  belongs_to :calendar_connection

  validates :record_type, inclusion: { in: RECORD_TYPES }
  validates :google_event_id, presence: true

  def key = [ record_type, record_id ]

  def starts_at = written["starts_at"] && Time.iso8601(written["starts_at"])
end
