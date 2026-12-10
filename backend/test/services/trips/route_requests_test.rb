require "test_helper"

# Counting what Google is asked, so travel stays inside the free requests (RouteRequestCount).
class RouteRequestsTest < ActiveSupport::TestCase
  def places = @places ||= %w[a b c].map { Place.create!(google_place_id: "ChIJplace#{_1}0000", address: _1) }

  test "every trip asked for is counted, for travel and for distance charges" do
    a, b, c = places
    with_trips do
      Trips.metres(from: a, to: b)
      Trips.routes([ [ a, c ], [ b, c ], [ c, c ] ])
    end
    assert_equal 3, RouteRequestCount.this_month, "a trip to the same place isn't asked for"
  end

  test "the free limit counts the requests about to be made, and only binds who asks for it" do
    a, b, c = places
    RouteRequestCount.add(9)
    with_trips do |google|
      assert_raises(Trips::NoneLeft) { Trips.routes([ [ a, b ], [ a, c ] ], free_only: 10) }
      assert_empty google.asked
      assert_equal 1, Trips.routes([ [ a, b ] ], free_only: 10).size
      assert_equal 7_200, Trips.metres(from: a, to: c), "a distance charge is still measured"
    end
  end

  test "Google's month starts at midnight Pacific time" do
    travel_to(t("2027-01-01 15:59")) { RouteRequestCount.add(5) }
    travel_to(t("2027-01-01 16:01")) do
      assert_equal 0, RouteRequestCount.this_month
      RouteRequestCount.add(2)
      assert_equal 2, RouteRequestCount.this_month
    end
  end
end
