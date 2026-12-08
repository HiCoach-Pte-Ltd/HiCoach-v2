# Every day: a place's map position is cleared once it has been held for 30 days, the longest
# Google allows (spec, "Lesson places from Google Maps, 8 Dec 2026"). The place itself stays.
class ClearPlacePositionsJob < ApplicationJob
  queue_as :default

  def perform
    Place.clear_old_positions!(now: Time.current)
  end
end
