require "test_helper"

# What RefreshRainJob asks NEA and keeps (spec, "Weather on the lesson card").
# Marcus's lesson is on Sat 12 Dec, 9:00 am to 10:00 am, at Farrer Park Tennis Centre.
class RainRefreshTest < ActiveSupport::TestCase
  FARRER = [ 1.312901, 103.850116 ].freeze

  TWO_HOUR = { "from" => "2026-12-11T20:00:00+08:00", "to" => "2026-12-11T22:00:00+08:00",
               "areas" => [ { "name" => "Kallang", "latitude" => 1.312, "longitude" => 103.862, "words" => "Thundery Showers" } ] }.freeze
  DAY = { "periods" => [ { "from" => "2026-12-12T06:00:00+08:00", "to" => "2026-12-12T12:00:00+08:00",
                           "regions" => { "south" => "Showers" } } ] }.freeze

  def place_marcus(position: FARRER)
    place = Place.create!(google_place_id: "ChIJfarrer02", latitude: position&.first, longitude: position&.last,
                          position_fetched_at: (t("2026-12-10 09:00") if position))
    lessons(:marcus_today).update_columns(place_id: place.id)
    place
  end

  def refresh(at) = Rain::Refresh.new(now: t(at)).call

  def reading(at, mm = {}) = { "at" => t(at).iso8601, "mm" => mm }

  # Every 5 minutes from 6:00 am to 8:45 am.
  def morning_readings
    (0..33).map { reading("2026-12-12 06:00").merge("at" => (t("2026-12-12 06:00") + (_1 * 5).minutes).iso8601) }
  end

  def feed(name) = WeatherFeed.find_by(name: name)

  def with_forecasts
    with_rain do |nea|
      nea.two_hour_answer = TWO_HOUR
      nea.day_answer = DAY
      yield nea
    end
  end

  test "nothing is asked while no lesson with a picked place is within 24 hours" do
    with_forecasts do |nea|
      refresh("2026-12-12 08:45")
      place_marcus
      refresh("2026-12-11 08:00") # 25 hours before
      refresh("2026-12-12 10:00") # the lesson has ended
      lessons(:marcus_today).update_columns(status: "cancelled")
      refresh("2026-12-12 08:45")
      assert_empty nea.asked
      assert_empty nea.forecasts_asked
      assert_equal 0, WeatherFeed.count
    end
  end

  test "a lesson within 24 hours gets NEA's forecasts, and from an hour before, the rain readings" do
    with_forecasts do |nea|
      place_marcus
      refresh("2026-12-11 20:00") # 13 hours before
      assert_equal [ :two_hour, :twenty_four_hour ], nea.forecasts_asked
      assert_empty nea.asked, "the rain readings wait for the hour before"
      assert_equal [ TWO_HOUR, t("2026-12-11 20:00") ], feed("nea_two_hour").then { [ _1.payload, _1.fetched_at ] }
      assert_equal [ DAY, t("2026-12-11 20:00") ], feed("nea_day").then { [ _1.payload, _1.fetched_at ] }
      assert_nil feed("nea_rain")

      refresh("2026-12-12 08:00")
      assert_equal [ Date.new(2026, 12, 12) ], nea.asked
    end
  end

  test "a group class with a picked place gets the forecasts too, while it is open" do
    with_forecasts do |nea|
      place = Place.create!(google_place_id: "ChIJfarrer02", latitude: FARRER.first, longitude: FARRER.last,
                            position_fetched_at: t("2026-12-10 09:00"))
      group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-13 16:00"),
                                       ends_at: t("2026-12-13 17:30"), location_name: "Farrer Park Tennis Centre", place: place,
                                       capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      refresh("2026-12-12 15:00") # 25 hours before
      assert_empty nea.forecasts_asked
      refresh("2026-12-12 20:00")
      assert_equal [ :two_hour, :twenty_four_hour ], nea.forecasts_asked

      group_class.update_columns(status: "cancelled")
      refresh("2026-12-13 08:00")
      assert_equal 2, nea.forecasts_asked.size, "a cancelled class asks nothing"
    end
  end

  test "the 2-hour forecast is read every 15 minutes, the 24-hour forecast every 30" do
    with_forecasts do |nea|
      place_marcus
      refresh("2026-12-11 20:00")
      refresh("2026-12-11 20:10")
      assert_equal [ :two_hour, :twenty_four_hour ], nea.forecasts_asked, "nothing is due after 10 minutes"

      refresh("2026-12-11 20:15")
      assert_equal [ :two_hour ], nea.forecasts_asked.drop(2)
      refresh("2026-12-11 20:30")
      assert_equal [ :two_hour, :two_hour, :twenty_four_hour ], nea.forecasts_asked.drop(2)
    end
  end

  test "rain readings: each run adds the day's newest, and fills in one that was incomplete" do
    with_rain do |nea|
      place_marcus
      nea.day = { "stations" => { "S1" => [ 1.3135, 103.851 ], "S2" => [ 1.44, 103.7 ] }, "readings" => morning_readings[..-2] + [ reading("2026-12-12 08:45", "S2" => 0) ] }

      refresh("2026-12-12 08:45")
      assert_equal [ Date.new(2026, 12, 12) ], nea.asked
      rain = feed("nea_rain").payload
      assert_equal %w[S1 S2], rain["stations"].keys.sort
      assert_equal [ t("2026-12-12 06:50"), t("2026-12-12 08:45") ], rain["readings"].values_at(0, -1).map { Time.zone.iso8601(_1["at"]) },
                   "readings older than 2 hours are dropped"
      assert_equal({ "S2" => 0 }, rain["readings"].last["mm"], "S1 hasn't reported yet")

      nea.day = { "stations" => {}, "readings" => [ reading("2026-12-12 08:50"), reading("2026-12-12 08:45", "S1" => 4.8, "S2" => 0) ] }
      refresh("2026-12-12 08:50")
      rain = feed("nea_rain").payload
      assert_equal [ "2026-12-12T08:40:00+08:00", "2026-12-12T08:45:00+08:00", "2026-12-12T08:50:00+08:00" ], rain["readings"].last(3).map { _1["at"] }
      assert_equal({ "S1" => 4.8, "S2" => 0 }, rain["readings"][-2]["mm"], "the fuller reading replaces the one kept")
      assert_equal %w[S1 S2], feed("nea_rain").payload["stations"].keys.sort
    end
  end

  test "the readings from the hour before a lesson still under way are kept for its card" do
    with_rain do |nea|
      place = place_marcus
      lessons(:marcus_today).update_columns(starts_at: t("2026-12-12 06:30"))
      GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-12 10:30"),
                         ends_at: t("2026-12-12 12:00"), location_name: "Farrer Park Tennis Centre", place: place,
                         capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      nea.day = { "stations" => {}, "readings" => morning_readings }
      refresh("2026-12-12 09:55")
      assert_equal t("2026-12-12 06:00"), Time.zone.iso8601(feed("nea_rain").payload["readings"].first["at"])
    end
  end

  test "rain readings are asked for only while a lesson starts within the next hour or so" do
    with_rain do |nea|
      place_marcus
      refresh("2026-12-12 07:50") # 70 minutes before
      assert_empty nea.asked
      refresh("2026-12-12 07:55")
      assert_equal 1, nea.asked.size
      asked = nea.asked.size
      refresh("2026-12-12 09:00") # the lesson has started
      assert_equal asked, nea.asked.size
    end
  end

  test "NEA out of reach leaves what was kept, and raises nothing" do
    with_forecasts do |nea|
      place_marcus
      refresh("2026-12-12 08:00")

      nea.down = true
      assert_nothing_raised { refresh("2026-12-12 08:45") }
      assert_equal [ TWO_HOUR, t("2026-12-12 08:00") ], feed("nea_two_hour").then { [ _1.payload, _1.fetched_at ] }
      assert_equal [ DAY, t("2026-12-12 08:00") ], feed("nea_day").then { [ _1.payload, _1.fetched_at ] }
      assert_equal t("2026-12-12 08:00"), feed("nea_rain").fetched_at

      nea.down = false
      refresh("2026-12-12 08:50")
      assert_equal t("2026-12-12 08:50"), feed("nea_two_hour").fetched_at, "the next run reads it again"
    end
  end

  test "NEA answering nonsense leaves what was kept, and raises nothing" do
    replies = []
    Rain.nea = Rain::Nea.new(http: ->(_request) { replies.shift })
    ok = ->(body) { Net::HTTPOK.new("1.1", "200", "").tap { _1.instance_variable_set(:@read, true); _1.instance_variable_set(:@body, body) } }
    place_marcus
    WeatherFeed.create!(name: "nea_two_hour", payload: TWO_HOUR, fetched_at: t("2026-12-12 08:00"))
    WeatherFeed.create!(name: "nea_day", payload: DAY, fetched_at: t("2026-12-12 08:00"))
    replies.push(ok.('{"data":{"items":"soon","area_metadata":[1,2]}}'), ok.('{"data":{"records":[{"periods":[{"regions":"all"}]}]}}'),
                 ok.("<html>"))
    assert_nothing_raised { refresh("2026-12-12 08:45") }
    assert_equal [ TWO_HOUR, DAY ], [ feed("nea_two_hour").payload, feed("nea_day").payload ]
    assert_nil feed("nea_rain")
  ensure
    Rain.nea = nil
  end

  test "a place whose position was cleared gets it back from Google, when Google can be asked" do
    with_rain do
      place = place_marcus(position: nil)
      refresh("2026-12-12 05:00")
      assert_not place.reload.position?(t("2026-12-12 05:00")), "place search is off"

      with_places do |google|
        refresh("2026-12-12 05:05")
        assert_equal [ [ "ChIJfarrer02", nil ] ], google.lookups
        assert place.reload.position?(t("2026-12-12 05:05"))
        refresh("2026-12-12 05:10")
        assert_equal 1, google.lookups.size, "a place with a position isn't asked about again"

        google.down = true
        place.update_columns(latitude: nil, longitude: nil, position_fetched_at: nil)
        assert_nothing_raised { refresh("2026-12-12 05:15") }
      end
    end
  end
end
