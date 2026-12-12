# One of NEA's island-wide feeds as RefreshRainJob last read it (spec, "Weather on the lesson
# card"). payload by name:
#   nea_two_hour  { "from", "to", "areas" => [ { "name", "latitude", "longitude", "words" } ] }
#   nea_day       { "periods" => [ { "from", "to", "regions" => { "north" => "Thundery Showers" } } ] }
#   nea_rain      { "stations" => { "S218" => [ latitude, longitude ] },
#                   "readings" => [ { "at", "mm" => { "S218" => mm in those 5 minutes } } ] }
# Times are ISO 8601. A reading lists the stations that had reported when it was read.
class WeatherFeed < ApplicationRecord
  TWO_HOUR = "nea_two_hour".freeze
  DAY = "nea_day".freeze
  RAIN = "nea_rain".freeze
  NAMES = [ TWO_HOUR, DAY, RAIN ].freeze

  validates :name, presence: true, uniqueness: true, inclusion: { in: NAMES }
  validates :fetched_at, presence: true
end
