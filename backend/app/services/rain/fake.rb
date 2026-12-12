module Rain
  # A stand-in for NEA in tests: it answers what a test gave it, and remembers what was asked.
  module Fake
    class Nea
      attr_accessor :down, :day, :two_hour_answer, :day_answer
      # The days whose rain readings were asked for.
      attr_reader :asked
      # The forecasts asked for, in order: :two_hour, :twenty_four_hour.
      attr_reader :forecasts_asked

      def initialize
        @down = false
        @asked = []
        @forecasts_asked = []
        @day = { "stations" => {}, "readings" => [] }
        # Empty forecasts, in the payload shape WeatherFeed keeps, until a test gives one.
        @two_hour_answer = { "from" => nil, "to" => nil, "areas" => [] }
        @day_answer = { "periods" => [] }
      end

      def rainfall(date:)
        down!
        @asked << date
        @day.deep_dup
      end

      def two_hour = forecast(:two_hour, @two_hour_answer)
      def twenty_four_hour = forecast(:twenty_four_hour, @day_answer)

      private

      def forecast(feed, answer)
        down!
        @forecasts_asked << feed
        answer.deep_dup
      end

      def down!
        raise Unavailable, "NEA couldn't be reached (test)" if @down
      end
    end
  end
end
