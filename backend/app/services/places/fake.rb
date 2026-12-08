module Places
  # Stands in for Google in tests: a few Singapore places kept in memory, found by a part of their name.
  class Fake
    # google place id => name, the rest of the address, latitude, longitude
    PLACES = {
      "ChIJkallang01" => [ "Kallang Tennis Centre", "52 Stadium Rd, Singapore", 1.306412, 103.874508 ],
      "ChIJfarrer02" => [ "Farrer Park Tennis Centre", "Rutland Rd, Singapore", 1.312901, 103.850116 ],
      "ChIJkallang03" => [ "Kallang Squash Centre", "8 Stadium Blvd, Singapore", 1.305033, 103.877204 ]
    }.freeze

    attr_accessor :down
    # What was asked, for tests to read: [text, session] and [google_place_id, session].
    attr_reader :searches, :lookups

    def initialize
      @down = false
      @searches = []
      @lookups = []
    end

    def suggest(text, session: nil)
      check!
      @searches << [ text, session ]
      PLACES.filter_map do |id, (name, address, _lat, _lng)|
        Suggestion.new(google_place_id: id, name: name, address: address) if name.downcase.include?(text.downcase)
      end
    end

    def details(google_place_id, session: nil)
      check!
      @lookups << [ google_place_id, session ]
      name, address, latitude, longitude = PLACES.fetch(google_place_id) { raise NotFound, "Google knows no such place" }
      Details.new(google_place_id: google_place_id, address: "#{name}, #{address}", latitude: latitude, longitude: longitude)
    end

    private

    def check!
      raise Unavailable, "Google couldn't be reached (test)" if @down
    end
  end
end
