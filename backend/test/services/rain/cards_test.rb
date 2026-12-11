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

  # stations: id => position; readings: time => { id => mm }, every other station dry. A station given
  # nil hasn't reported yet.
  def rain(stations, readings, fetched_at = "2026-12-12 08:45")
    WeatherFeed.create!(name: "nea_rain", fetched_at: t(fetched_at), payload: {
      "stations" => stations, "readings" => readings.map do |at, mm|
        { "at" => t("2026-12-12 #{at}").iso8601, "mm" => stations.transform_values { 0 }.merge(mm).compact }
      end
    })
  end

  test "the chance of rain is the highest among the blocks on either side of the lesson" do
    forecast("05:00" => 10, "08:00" => 60, "11:00" => 40, "14:00" => 90)
    assert_equal({ chance: 60, line: "60% chance of rain", card_line: "60%", check: nil }, card("2026-12-12 08:00"))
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

  test "the card's one line puts the chance and the rain check together, without the place" do
    assert_equal "60% · no rain as of 8:45 am", Copy.rain_card_line(60, false, as_of: t("2026-12-12 08:45"))
    assert_equal "60% · rain in the last hour", Copy.rain_card_line(60, true)
    assert_equal "0%", Copy.rain_card_line(0, nil)
    assert_equal "Rain in the last hour", Copy.rain_card_line(nil, true)
    assert_equal "No rain as of 8:45 am", Copy.rain_card_line(nil, false, as_of: t("2026-12-12 08:45"))
    assert_nil Copy.rain_card_line(nil, nil)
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
    forecast("08:00" => 60)
    assert_nil card("2026-12-12 07:59")[:check]
    assert card("2026-12-12 08:00")[:check][:rained]
    assert_not card("2026-12-12 08:55")[:check][:rained], "the rain at 7:50 am is more than an hour ago"
  end

  test "from the start until the lesson ends, the rain check stays as it was at the start" do
    rain({ "S1" => NEAR }, "08:10" => { "S1" => 1.0 }, "08:50" => {})
    forecast("08:00" => 60)
    [ "09:00", "09:59" ].each do |at|
      card = card("2026-12-12 #{at}")
      assert_equal "60% · rain in the hour before", card[:card_line]
      assert_equal({ rained: true, line: "Rain near Farrer Park Tennis Centre in the hour before the start", ask: nil }, card[:check])
    end
    assert_nil card("2026-12-12 10:00"), "the lesson has ended"
  end

  test "rain that falls after the start doesn't change the rain check" do
    rain({ "S1" => NEAR }, "08:50" => {}, "09:20" => { "S1" => 3.0 })
    card = card("2026-12-12 09:30")
    assert_equal "No rain in the hour before", card[:card_line]
    assert_equal "No rain near Farrer Park Tennis Centre in the hour before the start", card[:check][:line]
  end

  test "a lesson that started with no fresh reading has no rain check" do
    rain({ "S1" => NEAR }, "08:45" => {}, "09:20" => {})
    assert_nil card("2026-12-12 09:30")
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
    assert_equal({ chance: 60, line: "60% chance of rain", card_line: "60% · rain in the last hour",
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

  test "a place whose position was cleared keeps its chance of rain but has no rain check" do
    forecast("08:00" => 60)
    rain({ "S1" => NEAR }, "08:40" => { "S1" => 1.0 })
    @place.update_columns(latitude: nil, longitude: nil, position_fetched_at: nil)
    assert_equal({ chance: 60, line: "60% chance of rain", card_line: "60%", check: nil }, card("2026-12-12 08:45"))
  end

  test "a card whose forecast has fallen behind asks for a run now" do
    forecast({ "08:00" => 60 }, "2026-12-12 04:00")
    assert_no_enqueued_jobs { card("2026-12-12 08:00") } # the sources are off
    with_rain do
      assert_enqueued_with(job: RefreshRainJob) { card("2026-12-12 08:00") }
      RainForecast.update_all(fetched_at: t("2026-12-12 07:00"))
      rain({ "S1" => NEAR }, { "07:55" => {} }, "2026-12-12 07:55")
      assert_no_enqueued_jobs { card("2026-12-12 08:00") }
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
    forecast({ "08:00" => 60 }, "2026-12-12 07:00")
    rain({ "S1" => NEAR }, { "08:00" => {} }, "2026-12-12 08:00")
    with_rain do
      assert_no_enqueued_jobs { card("2026-12-12 08:15") }
      assert_enqueued_with(job: RefreshRainJob) { card("2026-12-12 08:16") }
    end
  end

  test "rain readings kept from long ago don't ask for a run while no lesson is within the hour" do
    forecast({ "08:00" => 60 }, "2026-12-12 05:00")
    rain({ "S1" => NEAR }, { "08:00" => {} }, "2026-12-11 08:00")
    with_rain do
      assert_no_enqueued_jobs { card("2026-12-12 07:00") }
    end
  end
end
