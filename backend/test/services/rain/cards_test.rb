require "test_helper"

# What a lesson card says about rain, from what RefreshRainJob has kept (spec, "Weather on the
# lesson card"). Marcus's lesson is on Sat 12 Dec, 9:00 am to 10:00 am, at Farrer Park Tennis Centre,
# whose nearest point of NEA's five regions is "south".
class RainCardsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  NEAR = [ 1.3135, 103.851 ].freeze   # about 120 m from the court
  FAR = [ 1.44, 103.7 ].freeze        # about 22 km away
  # Two of NEA's 47 areas, at the points its 2-hour forecast gives them.
  KALLANG = [ 1.312, 103.862 ].freeze # about 1.3 km from the court
  JURONG_WEST = [ 1.34, 103.7 ].freeze

  setup do
    @place = Place.create!(google_place_id: "ChIJfarrer02", latitude: 1.312901, longitude: 103.850116,
                           position_fetched_at: t("2026-12-10 09:00"))
    lessons(:marcus_today).update_columns(place_id: @place.id)
  end

  def marcus = lessons(:marcus_today).reload

  def card(at, lesson = marcus) = Rain::Cards.for([ lesson ], now: t(at))[lesson.id]

  # NEA's 2-hour forecast, for from..to on 12 Dec. areas: name => [position, words].
  def two_hour(from, to, areas, fetched_at = "2026-12-12 08:40")
    WeatherFeed.create!(name: "nea_two_hour", fetched_at: t(fetched_at), payload: {
      "from" => t("2026-12-12 #{from}").iso8601, "to" => t("2026-12-12 #{to}").iso8601,
      "areas" => areas.map { |name, ((latitude, longitude), words)| { "name" => name, "latitude" => latitude, "longitude" => longitude, "words" => words } }
    })
  end

  # NEA's 24-hour forecast. periods: [from, to, { region => words }], times on 12 Dec.
  def day(periods, fetched_at = "2026-12-12 08:40")
    WeatherFeed.create!(name: "nea_day", fetched_at: t(fetched_at), payload: {
      "periods" => periods.map { |from, to, regions| { "from" => t("2026-12-12 #{from}").iso8601, "to" => t("2026-12-12 #{to}").iso8601, "regions" => regions } }
    })
  end

  # stations: id => position; readings: time => { id => mm }, every other station dry. A station given
  # nil hasn't reported yet.
  def rain(stations, readings, fetched_at = "2026-12-12 08:45")
    WeatherFeed.create!(name: "nea_rain", fetched_at: t(fetched_at), payload: {
      "stations" => stations, "readings" => readings.map do |at, mm|
        { "at" => t("2026-12-12 #{at}").iso8601, "mm" => stations.transform_values { 0 }.merge(mm).compact }
      end
    })
  end

  def thundery_morning = day([ [ "06:00", "12:00", { "south" => "Thundery Showers", "central" => "Cloudy" } ] ], "2026-12-12 07:30")

  test "rainy words show as NEA's own words, in sentence case" do
    two_hour("08:30", "10:30", "Kallang" => [ KALLANG, "Thundery Showers" ], "Jurong West" => [ JURONG_WEST, "Fair (Day)" ])
    assert_equal({ forecast: "Thundery showers", line: "NEA's forecast: thundery showers", card_line: "Thundery showers", check: nil },
                 card("2026-12-12 08:40"))
  end

  test "words that don't mean rain say no rain is forecast" do
    two_hour("08:30", "10:30", "Kallang" => [ KALLANG, "Partly Cloudy (Day)" ], "Jurong West" => [ JURONG_WEST, "Showers" ])
    assert_equal({ forecast: "No rain forecast", line: "NEA's forecast: no rain", card_line: "No rain forecast", check: nil },
                 card("2026-12-12 08:40"))
  end

  test "rain, showers, drizzle and thundery words mean rain, in any letter case; others don't" do
    { "Light Rain" => "Light rain", "Passing Showers" => "Passing showers", "Drizzle" => "Drizzle", "SHOWERS" => "Showers",
      "Heavy Thundery Showers with Gusty Winds" => "Heavy thundery showers with gusty winds",
      "Thundery Showers (Night)" => "Thundery showers", "Fair & Warm" => "No rain forecast", "Partly Cloudy (Night)" => "No rain forecast",
      "Cloudy" => "No rain forecast", "Hazy" => "No rain forecast", "Windy" => "No rain forecast", "Mist" => "No rain forecast" }.each do |words, shown|
      assert_equal shown, Copy.rain_forecast(words), words
    end
  end

  test "a lesson starting within the 2-hour forecast's period uses its nearest area's words" do
    two_hour("07:30", "09:30", "Kallang" => [ KALLANG, "Thundery Showers" ], "Jurong West" => [ JURONG_WEST, "Fair (Day)" ])
    day([ [ "06:00", "12:00", { "south" => "Cloudy" } ] ])
    assert_equal "Thundery showers", card("2026-12-12 08:40")[:forecast]
  end

  test "a lesson starting after the 2-hour forecast's period uses its region's 24-hour forecast" do
    two_hour("06:30", "08:30", { "Kallang" => [ KALLANG, "Thundery Showers" ] }, "2026-12-12 06:40")
    day([ [ "06:00", "12:00", { "south" => "Light Showers", "central" => "Cloudy" } ] ], "2026-12-12 06:40")
    assert_equal "Light showers", card("2026-12-12 07:00")[:forecast], "the 2-hour forecast ends at 8:30 am"
  end

  test "the 24-hour forecast is for the region whose point is nearest the place" do
    day([ [ "06:00", "12:00", { "south" => "Cloudy", "central" => "Thundery Showers", "west" => "Showers" } ] ], "2026-12-12 04:50")
    assert_equal "No rain forecast", card("2026-12-12 05:00")[:forecast]
  end

  test "when the lesson touches several parts of the day, the wettest words win" do
    lessons(:marcus_today).update_columns(starts_at: t("2026-12-12 11:00"), ends_at: t("2026-12-12 13:00"))
    day([ [ "06:00", "12:00", { "south" => "Light Showers" } ], [ "12:00", "18:00", { "south" => "Thundery Showers" } ] ], "2026-12-12 05:50")
    assert_equal "Thundery showers", card("2026-12-12 06:00")[:forecast]
  end

  test "among words that are as wet, the earliest part of the day wins" do
    lessons(:marcus_today).update_columns(starts_at: t("2026-12-12 11:00"), ends_at: t("2026-12-12 13:00"))
    day([ [ "06:00", "12:00", { "south" => "Showers" } ], [ "12:00", "18:00", { "south" => "Moderate Rain" } ] ], "2026-12-12 05:50")
    assert_equal "Showers", card("2026-12-12 06:00")[:forecast]
  end

  test "a part of the day that ends when the lesson starts isn't counted" do
    day([ [ "00:00", "09:00", { "south" => "Thundery Showers" } ], [ "09:00", "12:00", { "south" => "Cloudy" } ] ], "2026-12-12 05:50")
    assert_equal "No rain forecast", card("2026-12-12 06:00")[:forecast]
  end

  test "the wettest: thundery or heavy, then showers, rain or moderate, then light, passing or drizzle" do
    { [ "Light Rain", "Showers" ] => "Showers", [ "Showers", "Thundery Showers" ] => "Thundery Showers",
      [ "Heavy Rain", "Thundery Showers" ] => "Heavy Rain", [ "Moderate Rain", "Passing Showers" ] => "Moderate Rain",
      [ "Drizzle", "Light Showers" ] => "Drizzle", [ "Cloudy", "Passing Showers" ] => "Passing Showers",
      [ "Cloudy", "Fair" ] => "Cloudy" }.each do |words, wettest|
      assert_equal wettest, Rain.wettest(words), words.inspect
    end
    assert_nil Rain.wettest([])
  end

  test "a 2-hour forecast read more than an hour ago is left off, and the 24-hour one used" do
    two_hour("08:30", "10:30", { "Kallang" => [ KALLANG, "Thundery Showers" ] }, "2026-12-12 07:39")
    day([ [ "06:00", "12:00", { "south" => "Cloudy" } ] ])
    assert_equal "No rain forecast", card("2026-12-12 08:40")[:forecast]
  end

  test "a 24-hour forecast read more than 6 hours ago is left off" do
    day([ [ "06:00", "12:00", { "south" => "Thundery Showers" } ] ], "2026-12-12 02:41")
    assert_equal "Thundery showers", card("2026-12-12 08:40")[:forecast]
    assert_nil card("2026-12-12 08:42"), "read 6 hours and a minute ago"
  end

  test "the card says nothing more than 24 hours ahead, once the lesson has ended, or for a lesson that is off" do
    day([ [ "06:00", "12:00", { "south" => "Thundery Showers" } ] ], "2026-12-11 08:00")
    assert_nil card("2026-12-11 08:59")
    assert_equal "Thundery showers", card("2026-12-11 09:00")[:forecast]

    WeatherFeed.update_all(fetched_at: t("2026-12-12 09:00"))
    assert_equal "Thundery showers", card("2026-12-12 09:59")[:forecast], "it stays while the lesson is on"
    assert_nil card("2026-12-12 10:00")

    lessons(:marcus_today).update_columns(status: "cancelled")
    assert_nil card("2026-12-12 09:30")
  end

  test "a lesson whose place was only typed has nothing to say" do
    thundery_morning
    lessons(:marcus_today).update_columns(place_id: nil)
    assert_empty Rain::Cards.for([ marcus ], now: t("2026-12-12 08:40"))
  end

  test "a place whose position was cleared has neither a forecast nor a rain check" do
    thundery_morning
    rain({ "S1" => NEAR }, "08:40" => { "S1" => 1.0 })
    @place.update_columns(latitude: nil, longitude: nil, position_fetched_at: nil)
    assert_nil card("2026-12-12 08:45")
  end

  test "the card's one line puts the forecast and the rain check together, without the place" do
    assert_equal "Thundery showers · no rain as of 8:45 am", Copy.rain_card_line("Thundery showers", false, as_of: t("2026-12-12 08:45"))
    assert_equal "No rain forecast · no rain as of 8:45 am", Copy.rain_card_line("No rain forecast", false, as_of: t("2026-12-12 08:45"))
    assert_equal "Thundery showers · rain in the last hour", Copy.rain_card_line("Thundery showers", true)
    assert_equal "Thundery showers · no rain in the hour before", Copy.rain_card_line("Thundery showers", false, started: true)
    assert_equal "No rain forecast", Copy.rain_card_line("No rain forecast", nil)
    assert_equal "Rain in the last hour", Copy.rain_card_line(nil, true)
    assert_equal "No rain as of 8:45 am", Copy.rain_card_line(nil, false, as_of: t("2026-12-12 08:45"))
    assert_nil Copy.rain_card_line(nil, nil)
  end

  test "with a forecast and the rain check, the card has both on one line and the page both sentences" do
    thundery_morning
    rain({ "S1" => NEAR }, "08:30" => {}, "08:45" => {})
    rain_card = card("2026-12-12 08:50")
    assert_equal "Thundery showers · no rain as of 8:45 am", rain_card[:card_line]
    assert_equal [ "NEA's forecast: thundery showers", "No rain near Farrer Park Tennis Centre as of 8:45 am" ],
                 [ rain_card[:line], rain_card[:check][:line] ]
  end

  test "in the hour before the start, rain at a station within 2 km shows with the message to send" do
    rain({ "S1" => NEAR, "S2" => FAR }, "07:40" => { "S1" => 2.0 }, "08:10" => { "S1" => 0.2 }, "08:45" => {})
    assert_equal({ rained: true, line: "Rain near Farrer Park Tennis Centre in the last hour",
                   ask: { label: "Ask Marcus about the court",
                          message: "Hi Marcus, it has rained near Farrer Park Tennis Centre in the last hour. " \
                                   "How does the court look? Is our 9:00 am lesson still on?" } },
                 card("2026-12-12 08:45")[:check])
  end

  test "rain only far away, or more than an hour ago, is no rain near the place" do
    rain({ "S1" => NEAR, "S2" => FAR }, "07:40" => { "S1" => 2.0 }, "08:10" => { "S2" => 5.0 }, "08:45" => {})
    assert_equal({ rained: false, line: "No rain near Farrer Park Tennis Centre as of 8:45 am", ask: nil },
                 card("2026-12-12 08:45")[:check])
  end

  test "a dry card says when the newest reading was for, not when it is looked at" do
    rain({ "S1" => NEAR }, "08:30" => {}, "08:35" => {})
    assert_equal "No rain as of 8:35 am", card("2026-12-12 08:44")[:card_line]
  end

  # On 11 Dec 2026 one station near a court gave its 4:00 pm reading, dry, minutes before the one
  # beside it gave 4.8 mm.
  test "a reading some stations near the place haven't given yet isn't called dry" do
    rain({ "S1" => NEAR, "S3" => [ 1.3140, 103.852 ] }, "08:35" => {}, "08:40" => { "S1" => nil })
    assert_equal "No rain as of 8:35 am", card("2026-12-12 08:44")[:card_line]
  end

  test "rain at the first station to report shows before the others have" do
    rain({ "S1" => NEAR, "S3" => [ 1.3140, 103.852 ] }, "08:35" => {}, "08:40" => { "S1" => nil, "S3" => 2.2 })
    assert_equal "Rain in the last hour", card("2026-12-12 08:44")[:card_line]
  end

  test "a station that stops reporting doesn't hold the time back" do
    rain({ "S1" => NEAR, "S3" => [ 1.3140, 103.852 ] },
         "08:30" => {}, "08:35" => { "S1" => nil }, "08:40" => { "S1" => nil })
    assert_equal "No rain as of 8:40 am", card("2026-12-12 08:44")[:card_line]
  end

  test "with no reading from a station near the place, there is no rain check" do
    rain({ "S1" => NEAR, "S2" => FAR }, "08:40" => { "S1" => nil })
    assert_nil card("2026-12-12 08:44")
  end

  test "with no station within 2 km, the nearest one counts" do
    rain({ "S2" => FAR, "S3" => [ 1.35, 103.85 ] }, "08:40" => { "S3" => 0.6 }, "08:45" => { "S2" => 1.0 })
    assert card("2026-12-12 08:45")[:check][:rained], "S3 is about 4 km away, and the nearest"
  end

  test "the rain check shows from an hour before the start" do
    rain({ "S1" => NEAR }, "07:50" => { "S1" => 1.0 }, "08:45" => {})
    thundery_morning
    assert_nil card("2026-12-12 07:59")[:check]
    assert card("2026-12-12 08:00")[:check][:rained]
    assert_not card("2026-12-12 08:55")[:check][:rained], "the rain at 7:50 am is more than an hour ago"
  end

  test "from the start until the lesson ends, the rain check stays as it was at the start" do
    rain({ "S1" => NEAR }, "08:10" => { "S1" => 1.0 }, "08:50" => {})
    day([ [ "06:00", "12:00", { "south" => "Thundery Showers" } ] ], "2026-12-12 09:00")
    [ "09:00", "09:59" ].each do |at|
      card = card("2026-12-12 #{at}")
      assert_equal "Thundery showers · rain in the hour before", card[:card_line]
      assert_equal({ rained: true, line: "Rain near Farrer Park Tennis Centre in the hour before the start", ask: nil }, card[:check])
    end
    assert_nil card("2026-12-12 10:00"), "the lesson has ended"
  end

  test "rain that falls after the start doesn't change the rain check" do
    rain({ "S1" => NEAR }, "08:50" => {}, "09:20" => { "S1" => 3.0 })
    day([ [ "06:00", "12:00", { "south" => "Cloudy" } ] ], "2026-12-12 09:00")
    card = card("2026-12-12 09:30")
    assert_equal "No rain forecast · no rain in the hour before", card[:card_line]
    assert_equal "No rain near Farrer Park Tennis Centre in the hour before the start", card[:check][:line]
  end

  test "once the lesson is under way, the forecast is for the rest of it" do
    two_hour("09:30", "11:30", { "Kallang" => [ KALLANG, "Showers" ] }, "2026-12-12 09:15")
    day([ [ "06:00", "12:00", { "south" => "Cloudy" } ] ], "2026-12-12 09:15")
    assert_equal "No rain forecast", card("2026-12-12 09:20")[:forecast], "before 9:30 am the 2-hour forecast isn't for it yet"
    assert_equal "Showers", card("2026-12-12 09:40")[:forecast]
  end

  test "a lesson that started with no fresh reading has no rain check" do
    rain({ "S1" => NEAR }, "08:45" => {}, "09:20" => {})
    assert_nil card("2026-12-12 09:30")
  end

  test "readings that stopped arriving more than 15 minutes ago say nothing" do
    rain({ "S1" => NEAR }, "08:20" => { "S1" => 1.0 })
    thundery_morning
    assert card("2026-12-12 08:34")[:check][:rained]
    assert_nil card("2026-12-12 08:35")[:check]
  end

  test "a group class shows the forecast and the rain check, with no message to send" do
    group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-12 09:00"),
                                     ends_at: t("2026-12-12 10:30"), location_name: "Farrer Park Tennis Centre", place: @place,
                                     capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
    thundery_morning
    rain({ "S1" => NEAR }, "08:10" => { "S1" => 0.2 }, "08:45" => {})
    assert_equal({ forecast: "Thundery showers", line: "NEA's forecast: thundery showers", card_line: "Thundery showers · rain in the last hour",
                   check: { rained: true, line: "Rain near Farrer Park Tennis Centre in the last hour", ask: nil } },
                 card("2026-12-12 08:45", group_class))
    now = t("2026-12-12 08:45")
    assert_equal card("2026-12-12 08:45", group_class), GroupClasses::Details.call(group_class, now: now)[:rain], "on its own screen"
    assert_nil card("2026-12-12 10:30", group_class), "the class has ended"
    group_class.update_columns(status: "cancelled")
    assert_nil card("2026-12-12 08:45", group_class)
  end

  test "a lesson link nobody has confirmed has no student to ask" do
    rain({ "S1" => NEAR }, "08:40" => { "S1" => 1.0 })
    lessons(:marcus_today).update_columns(status: "waiting_for_student", payer_id: nil)
    assert_equal [ true, nil ], card("2026-12-12 08:45")[:check].values_at(:rained, :ask)
  end

  test "a forecast not read again on time asks for a run now" do
    two_hour("07:00", "09:00", { "Kallang" => [ KALLANG, "Showers" ] }, "2026-12-12 07:00")
    day([ [ "06:00", "12:00", { "south" => "Cloudy" } ] ], "2026-12-12 07:00")
    assert_no_enqueued_jobs { card("2026-12-12 07:30") } # NEA is off
    with_rain do
      assert_no_enqueued_jobs { card("2026-12-12 07:25") }
      assert_enqueued_with(job: RefreshRainJob) { card("2026-12-12 07:26") }
    end
  end

  test "a 24-hour forecast not read again in 40 minutes asks for a run now" do
    two_hour("08:00", "10:00", { "Kallang" => [ KALLANG, "Showers" ] }, "2026-12-12 07:30")
    day([ [ "06:00", "12:00", { "south" => "Cloudy" } ] ], "2026-12-12 07:00")
    with_rain do
      assert_no_enqueued_jobs { card("2026-12-12 07:40") }
      assert_enqueued_with(job: RefreshRainJob) { card("2026-12-12 07:41") }
    end
  end

  test "Home is told a run is under way from when a card asks for it until the job is done" do
    cache, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new
    with_rain do
      assert_not Rain.loading?
      card("2026-12-12 08:00")
      assert Rain.loading?
      RefreshRainJob.perform_now
      assert_not Rain.loading?
      card("2026-12-12 08:00")
      assert_not Rain.loading?, "no second run is asked for within 2 minutes"
    end
  ensure
    Rails.cache = cache
  end

  test "rain readings that stopped being added in the hour before a lesson ask for a run now" do
    two_hour("08:00", "10:00", { "Kallang" => [ KALLANG, "Showers" ] }, "2026-12-12 08:10")
    day([ [ "06:00", "12:00", { "south" => "Cloudy" } ] ], "2026-12-12 08:10")
    rain({ "S1" => NEAR }, { "08:00" => {} }, "2026-12-12 08:00")
    with_rain do
      assert_no_enqueued_jobs { card("2026-12-12 08:15") }
      assert_enqueued_with(job: RefreshRainJob) { card("2026-12-12 08:16") }
    end
  end

  test "rain readings kept from long ago don't ask for a run while no lesson is within the hour" do
    two_hour("06:30", "08:30", { "Kallang" => [ KALLANG, "Showers" ] }, "2026-12-12 06:50")
    day([ [ "06:00", "12:00", { "south" => "Cloudy" } ] ], "2026-12-12 06:50")
    rain({ "S1" => NEAR }, { "08:00" => {} }, "2026-12-11 08:00")
    with_rain do
      assert_no_enqueued_jobs { card("2026-12-12 07:00") }
    end
  end
end
