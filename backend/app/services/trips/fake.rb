module Trips
  # Stands in for Google in tests: every trip is `default` metres unless `distances` says otherwise
  # for that pair of Google place ids ([from, to] => metres, or nil for no route). A trip takes a
  # minute for every `metres_a_minute`.
  class Fake
    attr_accessor :down, :default, :metres_a_minute
    attr_reader :distances, :asked

    def initialize(default: 7_200)
      @down = false
      @default = default
      @metres_a_minute = 600
      @distances = {}
      @asked = []
    end

    def route(from_id, to_id)
      raise Unavailable, "Google couldn't be reached (test)" if @down

      @asked << [ from_id, to_id ]
      metres = @distances.fetch([ from_id, to_id ]) { @default }
      metres && Route.new(metres: metres, seconds: metres * 60 / @metres_a_minute)
    end
  end
end
