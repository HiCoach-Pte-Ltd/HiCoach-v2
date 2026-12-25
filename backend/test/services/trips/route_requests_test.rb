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

  test "what a login asks for past its share of the month doesn't count for everybody, and only its own travel waits" do
    a, b, c = places
    lisa, daniel = users(:lisa), users(:daniel)
    RouteRequestCount.add(RouteRequestShare::STUDENT - 1, by: lisa)
    with_trips do |google|
      assert_equal 2, Trips.routes([ [ a, b ], [ a, c ] ], by: lisa).size, "a distance charge is still measured"
      assert_equal 2, google.asked.size

      # 201 in the month, of which 200 count: exactly one is left of 201.
      assert_equal 201, RouteRequestCount.this_month
      assert_raises(Trips::NoneLeft) { Trips.routes([ [ b, c ] ], by: daniel, free_only: 200) }
      assert_equal 1, Trips.routes([ [ b, c ] ], by: daniel, free_only: 201).size

      RouteRequestCount.add(RouteRequestShare::COACH - 1, by: daniel)
      assert_raises(Trips::ShareUsed) { Trips.routes([ [ c, b ] ], by: daniel, free_only: 8_000) }
      assert_equal 1, Trips.routes([ [ c, a ] ], by: coach_profiles(:new_coach).user, free_only: 8_000).size, "another coach's travel goes on"
      assert_equal 7_200, Trips.metres(from: c, to: b, by: daniel)
    end
  end

  test "a charge counts in the share of whoever picked the place, and staff have none" do
    home, court = places
    coach = coach_profiles(:daniel)
    coach.update!(trips_start_place: home, surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ])
    shares = -> { RouteRequestShare.where(month: RouteRequestCount.month).to_h { [ _1.user, _1.requests ] } }
    with_trips do
      assert_equal 3000, Surcharges.quote(coach, court).cents
      assert_equal({ coach.user => 1 }, shares.call)
      Surcharges.quote(coach, court, by: users(:lisa))
      Surcharges.quote(coach, court, by: nil)
    end
    assert_equal({ coach.user => 1, users(:lisa) => 1 }, shares.call)
    assert_equal 3, RouteRequestCount.this_month
  end

  test "staff are told once as a month passes the free number, for each kind, and nothing stops" do
    a, b, = places
    told = capture_error_reports(GoogleFree::Used) do
      RouteRequestCount.add(9_999)
      with_trips do
        assert_equal 7_200, Trips.metres(from: a, to: b)
        assert_equal 7_200, Trips.metres(from: b, to: a)
        assert_equal 7_200, Trips.metres(from: a, to: b)
      end
      PlaceRequestCount.create!(month: RouteRequestCount.month, kind: "suggestions", requests: 10_000)
      with_places { 2.times { Places.suggest("Kallang") } }
    end
    assert_equal [ "Google Maps bills the rest of this month's distances, at about US$5 for each 1,000",
                   "Google Maps bills the rest of this month's place suggestions, at about US$2.83 for each 1,000" ], told.map { _1.error.message }
  end

  test "suggestions and look-ups are counted when Google is asked" do
    counts = -> { PlaceRequestCount.pluck(:kind, :requests).to_h }
    with_places do |google|
      Places.suggest("Ka")
      assert_empty counts.call, "too few letters ask Google nothing"
      found = Places.suggest("Kallang").first
      2.times { Places.pick(found.google_place_id) } # the second is a place HiCoach has
      assert_equal({ "suggestions" => 1, "look_ups" => 1 }, counts.call)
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
