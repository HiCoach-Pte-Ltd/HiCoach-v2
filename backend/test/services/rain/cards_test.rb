require "test_helper"

# What a lesson card says about rain, from what RefreshRainJob has kept (spec, "Weather on the
# lesson card"). Marcus's lesson is on Sat 12 Dec, 9:00 am to 10:00 am, at Farrer Park Tennis Centre.
class RainCardsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  NEAR = [ 1.3135, 103.851 ].freeze   # about 120 m from the court
  FAR = [ 1.44, 103.7 ].freeze        # about 22 km away

  setup do
    @place = Place.create!(google_place_id: "ChIJfarrer02", latitude: 1.312901, longitude: 103.850116,
                           position_fetched_at: t("2026-12-10 09:00"))
    lessons(:marcus_today).update_columns(place_id: @place.id)
  end

  def marcus = lessons(:marcus_today).reload

  def card(at, lesson = marcus) = Rain::Cards.for([ lesson ], now: t(at))[lesson.id]

  # chances: time on 12 Dec => chance. No keyword arguments here, so a call can end in a bare hash.
  def forecast(chances, fetched_at = "2026-12-12 08:00")
    RainForecast.create!(place: @place, fetched_at: t(fetched_at),
                         blocks: chances.map { |at, chance| { "at" => t("2026-12-12 #{at}").iso8601, "chance" => chance } })
  end

  def two_hour(from, to, areas, fetched_at = "2026-12-12 08:40")
    WeatherFeed.create!(name: "nea_two_hour", fetched_at: t(fetched_at), payload: {
      "from" => t(from).iso8601, "to" => t(to).iso8601,
      "areas" => areas.map { |name, (latitude, longitude, words)| { "name" => name, "latitude" => latitude, "longitude" => longitude, "words" => words } }
    })
  end

  def day(periods)
    WeatherFeed.create!(name: "nea_day", fetched_at: t("2026-12-12 08:40"), payload: {
      "periods" => periods.map { |from, to, regions| { "from" => t(from).iso8601, "to" => t(to).iso8601, "regions" => regions } }
    })
  end

  # stations: id => position; readings: time => { id => mm }
  def rain(stations, readings)
    WeatherFeed.create!(name: "nea_rain", fetched_at: t("2026-12-12 08:45"), payload: {
      "stations" => stations, "readings" => readings.map { |at, wet| { "at" => t("2026-12-12 #{at}").iso8601, "wet" => wet } }
    })
  end

  test "the chance of rain is the highest among the blocks on either side of the lesson" do
    forecast("05:00" => 10, "08:00" => 60, "11:00" => 40, "14:00" => 90)
    assert_equal({ chance: 60, words: nil, sky: nil, line: "60% chance of rain", check: nil }, card("2026-12-12 08:00"))
  end

  test "a block exactly 3 hours from the lesson isn't counted" do
    forecast("06:00" => 80, "13:00" => 90, "09:30" => 5)
    assert_equal 5, card("2026-12-12 08:00")[:chance]
  end

  test "the card says nothing more than 24 hours ahead, once the lesson has ended, or for a lesson that is off" do
    forecast("08:00" => 60)
    assert_nil card("2026-12-11 08:59")
    assert_equal 60, card("2026-12-11 09:00")[:chance]
    assert_equal 60, card("2026-12-12 09:59")[:chance], "it stays while the lesson is on"
    assert_nil card("2026-12-12 10:00")

    lessons(:marcus_today).update_columns(status: "cancelled")
    assert_nil card("2026-12-12 08:00")
  end

  test "a lesson whose place was only typed has nothing to say" do
    forecast("08:00" => 60)
    lessons(:marcus_today).update_columns(place_id: nil)
    assert_empty Rain::Cards.for([ marcus ], now: t("2026-12-12 08:00"))
  end

  test "a forecast kept for more than 6 hours says nothing" do
    forecast({ "08:00" => 60 }, "2026-12-12 01:59")
    assert_nil card("2026-12-12 08:00")
  end

  test "within 2 hours of the start, NEA's words come from the nearest area" do
    two_hour("2026-12-12 08:30", "2026-12-12 10:30",
             "Kallang" => [ 1.312, 103.862, "Thundery Showers" ], "Jurong West" => [ 1.34, 103.7, "Fair (Day)" ])
    day([ [ "2026-12-12 06:00", "2026-12-12 12:00", { "south" => "Cloudy" } ] ])
    assert_equal({ chance: nil, words: "Thundery showers", sky: "thunder", line: "Thundery showers", check: nil }, card("2026-12-12 08:40"))
  end

  test "earlier than that, or when the 2-hour forecast has run out, they come from the region's part of the day" do
    two_hour("2026-12-12 06:00", "2026-12-12 08:00", "Kallang" => [ 1.312, 103.862, "Thundery Showers" ])
    day([ [ "2026-12-12 00:00", "2026-12-12 06:00", { "south" => "Fair (Night)", "central" => "Fair (Night)" } ],
          [ "2026-12-12 06:00", "2026-12-12 12:00", { "south" => "Partly Cloudy (Day)", "central" => "Showers" } ] ])
    # Farrer Park is nearest the point NEA labels "south".
    assert_equal "Partly cloudy", card("2026-12-12 05:00")[:words], "4 hours before: the 24-hour forecast"
    assert_equal "Partly cloudy", card("2026-12-12 08:30")[:words], "the 2-hour forecast kept ended at 8:00 am"
  end

  test "the two halves make one line" do
    forecast("08:00" => 60)
    two_hour("2026-12-12 08:30", "2026-12-12 10:30", "Kallang" => [ 1.312, 103.862, "Thundery Showers" ])
    assert_equal "60% chance of rain · Thundery showers", card("2026-12-12 08:40")[:line]
  end

  test "the icon follows NEA's words, with night icons for a lesson from 7 pm to before 7 am" do
    day = t("2026-12-12 09:00")
    night = t("2026-12-12 23:30")
    { "Cloudy" => %w[cloudy cloudy], "Partly cloudy" => %w[partly_cloudy_day partly_cloudy_night], "Fair" => %w[sunny clear_night],
      "Fair and warm" => %w[sunny clear_night], "Thundery showers" => %w[thunder thunder], "Heavy rain" => %w[rain rain],
      "Passing showers" => %w[rain rain], "Hazy" => %w[haze haze], "Mist" => %w[haze haze], "Windy" => %w[wind wind],
      "Something new" => [ nil, nil ], nil => [ nil, nil ] }.each do |words, (by_day, by_night)|
      assert_equal [ by_day, by_night ], [ Copy.rain_sky(words, day), Copy.rain_sky(words, night) ], words.inspect
    end
    assert_equal "sunny", Copy.rain_sky("Fair", t("2026-12-12 07:00"))
    assert_equal "clear_night", Copy.rain_sky("Fair", t("2026-12-12 19:00"))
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
    assert_equal({ rained: false, line: "No rain near Farrer Park Tennis Centre in the last hour", ask: nil },
                 card("2026-12-12 08:45")[:check])
  end

  test "with no station within 2 km, the nearest one counts" do
    rain({ "S2" => FAR, "S3" => [ 1.35, 103.85 ] }, "08:40" => { "S3" => 0.6 }, "08:45" => { "S2" => 1.0 })
    assert card("2026-12-12 08:45")[:check][:rained], "S3 is about 4 km away, and the nearest"
  end

  test "the rain check shows only from an hour before the start until the start" do
    rain({ "S1" => NEAR }, "07:50" => { "S1" => 1.0 }, "08:45" => {})
    forecast("08:00" => 60)
    assert_nil card("2026-12-12 07:59")[:check]
    assert card("2026-12-12 08:00")[:check][:rained]
    assert_not card("2026-12-12 08:55")[:check][:rained], "the rain at 7:50 am is more than an hour ago"
    assert_nil card("2026-12-12 09:00")[:check], "the lesson has started"
  end

  test "readings that stopped arriving more than 15 minutes ago say nothing" do
    rain({ "S1" => NEAR }, "08:20" => { "S1" => 1.0 })
    forecast("08:00" => 60)
    assert card("2026-12-12 08:34")[:check][:rained]
    assert_nil card("2026-12-12 08:35")[:check]
  end

  test "a group class shows the chance of rain and the rain check, with no message to send" do
    group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-12 09:00"),
                                     ends_at: t("2026-12-12 10:30"), location_name: "Farrer Park Tennis Centre", place: @place,
                                     capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
    forecast("08:00" => 60)
    rain({ "S1" => NEAR }, "08:10" => { "S1" => 0.2 }, "08:45" => {})
    assert_equal({ chance: 60, words: nil, sky: nil, line: "60% chance of rain",
                   check: { rained: true, line: "Rain near Farrer Park Tennis Centre in the last hour", ask: nil } },
                 card("2026-12-12 08:45", group_class))
    assert_nil card("2026-12-12 10:30", group_class), "the class has ended"
    group_class.update_columns(status: "cancelled")
    assert_nil card("2026-12-12 08:45", group_class)
  end

  test "a lesson link nobody has confirmed has no student to ask" do
    rain({ "S1" => NEAR }, "08:40" => { "S1" => 1.0 })
    lessons(:marcus_today).update_columns(status: "waiting_for_student", payer_id: nil)
    assert_equal [ true, nil ], card("2026-12-12 08:45")[:check].values_at(:rained, :ask)
  end

  test "a place whose position was cleared keeps its chance of rain but has no words or rain check" do
    forecast("08:00" => 60)
    two_hour("2026-12-12 08:30", "2026-12-12 10:30", "Kallang" => [ 1.312, 103.862, "Thundery Showers" ])
    rain({ "S1" => NEAR }, "08:40" => { "S1" => 1.0 })
    @place.update_columns(latitude: nil, longitude: nil, position_fetched_at: nil)
    assert_equal({ chance: 60, words: nil, sky: nil, line: "60% chance of rain", check: nil }, card("2026-12-12 08:45"))
  end

  test "a card whose forecast has fallen behind asks for a run now" do
    forecast({ "08:00" => 60 }, "2026-12-12 04:00")
    assert_no_enqueued_jobs { card("2026-12-12 08:00") } # the sources are off
    with_rain do
      assert_enqueued_with(job: RefreshRainJob) { card("2026-12-12 08:00") }
      RainForecast.update_all(fetched_at: t("2026-12-12 07:00"))
      two_hour("2026-12-12 07:30", "2026-12-12 09:30", {}, "2026-12-12 07:50")
      assert_no_enqueued_jobs { card("2026-12-12 08:00") }
    end
  end
end
