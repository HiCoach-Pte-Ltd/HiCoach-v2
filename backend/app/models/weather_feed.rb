# One of NEA's island-wide feeds as RefreshRainJob last read it (spec, "Weather on the lesson
# card"). Only NEA's rain readings are kept: its forecasts in words were dropped with them from the
# card (Joshua, 9 Dec 2026). payload by name:
#   nea_rain      { "stations" => { "S218" => [ latitude, longitude ] },
#                   "readings" => [ { "at", "mm" => { "S218" => mm in those 5 minutes } } ] }
# Times are ISO 8601. A reading lists the stations that had reported when it was read.
class WeatherFeed < ApplicationRecord
  RAIN = "nea_rain".freeze
  NAMES = [ RAIN ].freeze

  validates :name, presence: true, uniqueness: true, inclusion: { in: NAMES }
  validates :fetched_at, presence: true
end
