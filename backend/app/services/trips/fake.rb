module Trips
  # Stands in for Google in tests: every trip is `default` metres unless `distances` says otherwise
  # for that pair of Google place ids ([from, to] => metres, or nil for no route).
  class Fake
    attr_accessor :down, :default
    attr_reader :distances, :asked

    def initialize(default: 7_200)
      @down = false
      @default = default
      @distances = {}
      @asked = []
    end

    def metres(from_id, to_id)
      raise Unavailable, "Google couldn't be reached (test)" if @down

      @asked << [ from_id, to_id ]
      @distances.fetch([ from_id, to_id ]) { @default }
    end
  end
end
