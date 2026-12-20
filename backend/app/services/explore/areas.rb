module Explore
  # The areas a student picks in Find a coach (spec, "Find a coach, 14 Dec 2026"): Singapore's towns and
  # estates, each with one centre point, kept here so a search asks Google nothing and nothing the student
  # types leaves the server. The centres are approximate, read from the towns' and planning areas' places on
  # a map to about 100 m, and only ever used to say "about 4 km": a straight line from the centre to where a
  # coach's trips start, to the whole km.
  module Areas
    Area = Data.define(:key, :name, :latitude, :longitude)

    EARTH_RADIUS_KM = 6371.0088

    # name, latitude, longitude
    CENTRES = [
      [ "Ang Mo Kio", 1.3691, 103.8454 ], [ "Bedok", 1.3236, 103.9273 ], [ "Bishan", 1.3526, 103.8352 ],
      [ "Boon Lay", 1.3387, 103.7060 ], [ "Bukit Batok", 1.3490, 103.7496 ], [ "Bukit Merah", 1.2819, 103.8239 ],
      [ "Bukit Panjang", 1.3774, 103.7719 ], [ "Bukit Timah", 1.3294, 103.8021 ], [ "Changi", 1.3644, 103.9915 ],
      [ "Choa Chu Kang", 1.3840, 103.7470 ], [ "Clementi", 1.3162, 103.7649 ], [ "Downtown Core", 1.2900, 103.8520 ],
      [ "East Coast", 1.3053, 103.9122 ], [ "Geylang", 1.3201, 103.8918 ], [ "Hougang", 1.3612, 103.8863 ],
      [ "Jurong East", 1.3329, 103.7436 ], [ "Jurong West", 1.3404, 103.7090 ], [ "Kallang", 1.3115, 103.8714 ],
      [ "Marine Parade", 1.3020, 103.9070 ], [ "Novena", 1.3204, 103.8438 ], [ "Orchard", 1.3048, 103.8318 ],
      [ "Pasir Ris", 1.3721, 103.9474 ], [ "Punggol", 1.4043, 103.9021 ], [ "Queenstown", 1.2942, 103.7861 ],
      [ "Sembawang", 1.4491, 103.8185 ], [ "Sengkang", 1.3868, 103.8914 ], [ "Sentosa", 1.2494, 103.8303 ],
      [ "Serangoon", 1.3554, 103.8679 ], [ "Tampines", 1.3496, 103.9568 ], [ "Tengah", 1.3740, 103.7290 ],
      [ "Tiong Bahru", 1.2862, 103.8327 ], [ "Toa Payoh", 1.3343, 103.8563 ], [ "Woodlands", 1.4382, 103.7890 ],
      [ "Yishun", 1.4304, 103.8354 ]
    ].freeze

    LIST = CENTRES.map { |name, lat, lng| Area.new(key: name.parameterize, name: name, latitude: lat, longitude: lng) }
                  .sort_by(&:name).freeze
    BY_KEY = LIST.index_by(&:key).freeze

    # The area with that key (from the address, "tampines"), or nil.
    def self.find(key) = BY_KEY[key.to_s]

    # What a card says about a whole number of km from the area: "About 4 km from Tampines", "Under 1 km from
    # Tampines".
    def self.distance_line(km, area) = "#{km.zero? ? 'Under 1 km' : "About #{km} km"} from #{area.name}"

    # The straight-line distance in km from the area's centre to a point.
    def self.km(area, latitude, longitude)
      from = [ area.latitude, area.longitude ].map { Math::PI / 180 * _1 }
      to = [ latitude, longitude ].map { Math::PI / 180 * _1.to_f }
      dlat = to[0] - from[0]
      dlng = to[1] - from[1]
      a = Math.sin(dlat / 2)**2 + Math.cos(from[0]) * Math.cos(to[0]) * Math.sin(dlng / 2)**2
      2 * EARTH_RADIUS_KM * Math.asin(Math.sqrt(a))
    end
  end
end
