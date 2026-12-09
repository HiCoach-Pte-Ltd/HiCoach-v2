require "test_helper"

# What RefreshRainJob asks the weather sources and keeps (spec, "Weather on the lesson card").
# Marcus's lesson is on Sat 12 Dec, 9:00 am to 10:00 am, at Farrer Park Tennis Centre.
class RainRefreshTest < ActiveSupport::TestCase
  FARRER = [ 1.312901, 103.850116 ].freeze

  def place_marcus(position: FARRER)
    place = Place.create!(google_place_id: "ChIJfarrer02", latitude: position&.first, longitude: position&.last,
                          position_fetched_at: (t("2026-12-10 09:00") if position))
    lessons(:marcus_today).update_columns(place_id: place.id)
    place
  end

  def refresh(at) = Rain::Refresh.new(now: t(at)).call

  def reading(at, wet = {}) = { "at" => t(at).iso8601, "wet" => wet }

  # Every 5 minutes from 6:00 am to 8:45 am.
  def morning_readings
    (0..33).map { reading("2026-12-12 06:00").merge("at" => (t("2026-12-12 06:00") + (_1 * 5).minutes).iso8601) }
  end

  def feed(name) = WeatherFeed.find_by(name: name)

  test "nothing is asked while no lesson with a picked place is within 24 hours" do
    with_rain do |forecaster, nea|
      refresh("2026-12-12 08:45")
      place_marcus
      refresh("2026-12-11 08:00") # 25 hours before
      refresh("2026-12-12 10:00") # the lesson has ended
      lessons(:marcus_today).update_columns(status: "cancelled")
      refresh("2026-12-12 08:45")
      assert_empty nea.asked
      assert_empty forecaster.asked
    end
  end

  test "a lesson within 24 hours gets its forecasts, and from an hour before, the rain readings" do
    with_rain do |forecaster, nea|
      place = place_marcus
      forecaster.blocks = [ Rain::Block.new(at: t("2026-12-12 08:00"), chance: 60) ]
      nea.two_hour_answer = { "from" => t("2026-12-11 20:00").iso8601, "to" => t("2026-12-11 22:00").iso8601, "areas" => [] }

      refresh("2026-12-11 20:00") # 13 hours before
      assert_equal [ :two_hour, :twenty_four_hour ], nea.asked
      assert_equal [ FARRER ], forecaster.asked
      kept = RainForecast.find_by!(place: place)
      assert_equal [ { "at" => "2026-12-12T08:00:00+08:00", "chance" => 60 } ], kept.blocks
      assert_equal t("2026-12-11 20:00"), kept.fetched_at
      assert_equal t("2026-12-11 20:00"), feed("nea_two_hour").fetched_at
      assert_nil feed("nea_rain")
    end
  end

  test "a group class with a picked place gets its forecast too, while it is open" do
    with_rain do |forecaster, _nea|
      place = Place.create!(google_place_id: "ChIJfarrer02", latitude: FARRER.first, longitude: FARRER.last,
                            position_fetched_at: t("2026-12-10 09:00"))
      group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-12 16:00"),
                                       ends_at: t("2026-12-12 17:30"), location_name: "Farrer Park Tennis Centre", place: place,
                                       capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      refresh("2026-12-11 15:00") # 25 hours before
      assert_empty forecaster.asked
      refresh("2026-12-11 20:00")
      assert_equal [ FARRER ], forecaster.asked

      group_class.update_columns(status: "cancelled")
      refresh("2026-12-12 08:00")
      assert_equal 1, forecaster.asked.size, "a cancelled class asks nothing"
    end
  end

  test "each source is asked again at its own pace" do
    with_rain do |forecaster, nea|
      place_marcus
      refresh("2026-12-11 20:00")
      refresh("2026-12-11 20:10")
      assert_equal [ :two_hour, :twenty_four_hour ], nea.asked, "nothing is due after 10 minutes"

      refresh("2026-12-11 20:15")
      assert_equal [ :two_hour ], nea.asked.drop(2), "the 2-hour forecast every 15 minutes"
      refresh("2026-12-11 20:30")
      assert_equal [ :two_hour, :twenty_four_hour ], nea.asked.drop(3), "the 24-hour forecast every 30"
      assert_equal 1, forecaster.asked.size

      refresh("2026-12-11 23:00")
      assert_equal 2, forecaster.asked.size, "the chance of rain every 3 hours"
      assert_equal 1, RainForecast.count
    end
  end

  test "rain readings: the day is read once to fill the last hour, then only the newest is added" do
    with_rain do |_forecaster, nea|
      place_marcus
      nea.latest = { "stations" => { "S1" => [ 1.3135, 103.851 ] }, "readings" => [ reading("2026-12-12 08:45", "S1" => 0.4) ] }
      nea.day = { "stations" => { "S1" => [ 1.3135, 103.851 ], "S2" => [ 1.44, 103.7 ] }, "readings" => morning_readings }

      refresh("2026-12-12 08:45")
      assert_equal [ :rainfall, [ :rainfall, Date.new(2026, 12, 12) ] ], nea.asked.last(2)
      rain = feed("nea_rain").payload
      assert_equal %w[S1 S2], rain["stations"].keys.sort
      assert_equal [ t("2026-12-12 06:50"), t("2026-12-12 08:45") ], rain["readings"].values_at(0, -1).map { Time.zone.iso8601(_1["at"]) },
                   "readings older than 2 hours are dropped"
      assert_equal({ "S1" => 0.4 }, rain["readings"].last["wet"], "the newest reading isn't replaced by the day's copy")

      nea.latest = { "stations" => {}, "readings" => [ reading("2026-12-12 08:50") ] }
      refresh("2026-12-12 08:50")
      assert_equal :rainfall, nea.asked.last
      assert_equal 1, nea.asked.count { _1.is_a?(Array) }, "the day isn't read again"
      assert_equal t("2026-12-12 08:50"), Time.zone.iso8601(feed("nea_rain").payload["readings"].last["at"])
      assert_equal %w[S1 S2], feed("nea_rain").payload["stations"].keys.sort
    end
  end

  test "rain readings are asked for only while a lesson starts within the next hour or so" do
    with_rain do |_forecaster, nea|
      place_marcus
      refresh("2026-12-12 07:50") # 70 minutes before
      assert_not_includes nea.asked, :rainfall
      refresh("2026-12-12 07:55")
      assert_includes nea.asked, :rainfall
      asked = nea.asked.size
      refresh("2026-12-12 09:00") # the lesson has started
      assert_not_includes nea.asked.drop(asked), :rainfall
    end
  end

  test "a source that can't be reached is left for the next run, and what was kept stays" do
    with_rain do |forecaster, nea|
      place = place_marcus
      forecaster.blocks = [ Rain::Block.new(at: t("2026-12-12 08:00"), chance: 60) ]
      refresh("2026-12-12 05:00")

      forecaster.down = true
      nea.down = true
      assert_nothing_raised { refresh("2026-12-12 08:45") }
      assert_equal t("2026-12-12 05:00"), RainForecast.find_by!(place: place).fetched_at
      assert_equal t("2026-12-12 05:00"), feed("nea_two_hour").fetched_at
      assert_nil feed("nea_rain")
    end
  end

  test "a place whose position was cleared gets it back from Google first, when Google can be asked" do
    with_rain do |forecaster, _nea|
      place = place_marcus(position: nil)
      refresh("2026-12-12 05:00")
      assert_empty forecaster.asked, "place search is off"

      with_places do |google|
        refresh("2026-12-12 05:05")
        assert_equal [ [ "ChIJfarrer02", nil ] ], google.lookups
        assert_equal [ FARRER ], forecaster.asked
        assert place.reload.position?(t("2026-12-12 05:05"))

        google.down = true
        place.update_columns(latitude: nil, longitude: nil, position_fetched_at: nil)
        RainForecast.delete_all
        assert_nothing_raised { refresh("2026-12-12 05:10") }
        assert_equal 1, forecaster.asked.size
      end
    end
  end

  test "forecasts of places with no lesson any more are dropped after 2 days" do
    with_rain do |_forecaster, _nea|
      place_marcus
      old = Place.create!(google_place_id: "ChIJold")
      RainForecast.create!(place: old, blocks: [], fetched_at: t("2026-12-10 04:00"))
      refresh("2026-12-12 05:00")
      assert_equal [ "ChIJfarrer02" ], RainForecast.includes(:place).map { _1.place.google_place_id }
    end
  end

  test "with only NEA, or only OpenWeather, the other is left out" do
    with_rain do |forecaster, nea|
      place_marcus
      Rain.forecaster = nil
      refresh("2026-12-12 05:00")
      assert_equal [ :two_hour, :twenty_four_hour ], nea.asked
      assert_equal 0, RainForecast.count

      Rain.forecaster = forecaster
      Rain.nea = nil
      refresh("2026-12-12 08:45")
      assert_equal 2, nea.asked.size
      assert_equal 1, RainForecast.count
    end
  end
end
