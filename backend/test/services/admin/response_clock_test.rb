require "test_helper"

# How long an answer took, leaving out 10 pm to 10 am unless the answer came then (Joshua, 9 Dec 2026).
module Admin
  class ResponseClockTest < ActiveSupport::TestCase
    def took(from, to) = ResponseClock.seconds(t(from), t(to)) / 60

    test "the night isn't counted when the answer comes in the day" do
      assert_equal 30, took("2026-12-11 23:00", "2026-12-12 10:30")
      assert_equal 45, took("2026-12-11 21:30", "2026-12-12 10:15") # 30 min that evening, 15 the next morning
      assert_equal 120, took("2026-12-11 14:00", "2026-12-11 16:00")
    end

    test "an answer in the night counts the night up to it" do
      assert_equal 20, took("2026-12-11 23:00", "2026-12-11 23:20")
      assert_equal 90, took("2026-12-11 21:30", "2026-12-11 23:00")
      assert_equal 15, took("2026-12-12 08:30", "2026-12-12 08:45")
    end

    test "words" do
      assert_equal [ "1 min", "45 min", "1 h", "3 h 10 min" ], [ 20, 2700, 3600, 11_400 ].map { ResponseClock.words(_1) }
    end
  end
end
