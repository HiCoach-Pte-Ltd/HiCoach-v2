# OpenWeather's chance of rain at one lesson place (spec, "Weather on the lesson card"): blocks is
# a list of { "at" => ISO 8601 time, "chance" => 0 to 100 }, one for each 3 hours ahead.
# RefreshRainJob asks for it again every 3 hours while the place has a lesson in the next 24 hours.
class RainForecast < ApplicationRecord
  belongs_to :place

  validates :fetched_at, presence: true
  validates :place_id, uniqueness: true
end
