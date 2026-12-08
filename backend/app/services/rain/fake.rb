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
      attr_accessor :down, :latest, :day, :two_hour_answer, :day_answer
      # The feeds asked for: :rainfall, [:rainfall, date], :two_hour, :twenty_four_hour.
      attr_reader :asked

      def initialize
        @down = false
        @asked = []
        @latest = { "stations" => {}, "readings" => [] }
        @day = { "stations" => {}, "readings" => [] }
        @two_hour_answer = { "from" => nil, "to" => nil, "areas" => [] }
        @day_answer = { "periods" => [] }
      end

      def rainfall(date: nil)
        answer(date ? [ :rainfall, date ] : :rainfall, date ? @day : @latest)
      end

      def two_hour = answer(:two_hour, @two_hour_answer)
      def twenty_four_hour = answer(:twenty_four_hour, @day_answer)

      private

      def answer(feed, payload)
        raise Unavailable, "NEA couldn't be reached (test)" if @down

        @asked << feed
        payload.deep_dup
      end
    end
  end
end
