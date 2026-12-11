module Rain
  # Stand-ins for OpenWeather and NEA in tests: they answer what a test gave them, and remember what
  # was asked.
  module Fake
    class Forecaster
      attr_accessor :down, :blocks
      # The positions asked about: [latitude, longitude].
      attr_reader :asked

      def initialize
        @down = false
        @blocks = []
        @asked = []
      end

      def forecast(latitude, longitude)
        raise Unavailable, "OpenWeather couldn't be reached (test)" if @down

        @asked << [ latitude.to_f, longitude.to_f ]
        @blocks
      end
    end

    class Nea
      attr_accessor :down, :day
      # The days asked for.
      attr_reader :asked

      def initialize
        @down = false
        @asked = []
        @day = { "stations" => {}, "readings" => [] }
      end

      def rainfall(date:)
        raise Unavailable, "NEA couldn't be reached (test)" if @down

        @asked << date
        @day.deep_dup
      end
    end
  end
end
