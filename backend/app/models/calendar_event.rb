# A lesson or group class HiCoach wrote into a person's "HiCoach" calendar, at Google or on an iPhone.
# google_event_id is Google's id for the event, or on an iPhone the key HiCoach gave it
# (PhoneCalendars::Phone). written is the event as HiCoach last wrote it: summary, location,
# description, starts_at and ends_at. unseen: told to an iPhone, not yet seen there as written.
class CalendarEvent < ApplicationRecord
  RECORD_TYPES = %w[Lesson GroupClass].freeze

  belongs_to :calendar_connection

  validates :record_type, inclusion: { in: RECORD_TYPES }
  validates :google_event_id, presence: true

  def key = [ record_type, record_id ]

  def starts_at = written["starts_at"] && Time.iso8601(written["starts_at"])
end
