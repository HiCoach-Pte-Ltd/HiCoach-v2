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
      attr_accessor :down, :latest, :day
      # The feeds asked for: :rainfall, [:rainfall, date].
      attr_reader :asked

      def initialize
        @down = false
        @asked = []
        @latest = { "stations" => {}, "readings" => [] }
        @day = { "stations" => {}, "readings" => [] }
      end

      def rainfall(date: nil)
        answer(date ? [ :rainfall, date ] : :rainfall, date ? @day : @latest)
      end

      private

      def answer(feed, payload)
        raise Unavailable, "NEA couldn't be reached (test)" if @down

        @asked << feed
        payload.deep_dup
      end
    end
  end
end
