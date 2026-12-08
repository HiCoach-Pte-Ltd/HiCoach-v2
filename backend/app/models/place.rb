# A place picked from Google's suggestions (spec, "Lesson places from Google Maps, 8 Dec 2026"):
# Google's id for it, its address, and where it is on the map. The id may be kept for as long as
# needed; Google allows the position to be kept for 30 days, so it carries the time it was fetched
# and is cleared once that has passed (Places.refresh asks for it again when a lesson needs it).
# The words shown for a lesson's place stay with the lesson (location_name), not here.
class Place < ApplicationRecord
  POSITION_LIFE = 30.days

  validates :google_place_id, presence: true, uniqueness: true, format: { with: Places::GOOGLE_PLACE_ID }

  # Is there a position Google still allows HiCoach to hold?
  def position?(now = Time.current)
    latitude.present? && longitude.present? && position_fetched_at.present? && position_fetched_at > now - POSITION_LIFE
  end

  # Clears every position held for 30 days or more. Returns how many were cleared.
  def self.clear_old_positions!(now: Time.current)
    where(position_fetched_at: ..(now - POSITION_LIFE))
      .update_all(latitude: nil, longitude: nil, position_fetched_at: nil, updated_at: now)
  end
end
