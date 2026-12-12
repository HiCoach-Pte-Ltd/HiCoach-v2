require "test_helper"

# How HiCoach reads NEA's feeds on data.gov.sg. The answers are cut-down copies of what the feeds
# returned on 9 Dec 2026. No request leaves the test.
class RainNeaTest < ActiveSupport::TestCase
  setup do
    @requests = []
    @replies = []
    @nea = Rain::Nea.new(http: method(:answer))
  end

  def answer(request)
    @requests << request
    @replies.shift || flunk("a request nobody expected: #{request.path}")
  end

  def reply(code, body)
    response = Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s).new("1.1", code.to_s, "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, body.is_a?(String) ? body : body.to_json)
    response
  end

  def station(id, latitude, longitude)
    { id: id, deviceId: id, name: "Station #{id}", location: { latitude: latitude, longitude: longitude } }
  end

  test "rain readings keep each station's position and what every station that reported measured" do
    @replies << reply(200, code: 0, errorMsg: "", data: {
      stations: [ station("S218", 1.36491, 103.75065), station("S50", 1.3337, 103.7768), { id: "S0" } ],
      readings: [ { timestamp: "2026-12-09T01:30:00+08:00",
                    data: [ { stationId: "S218", value: 0 }, { stationId: "S50", value: 0.4 }, { stationId: "S0", value: nil } ] } ],
      readingType: "TB1 Rainfall 5 Minute Total F", readingUnit: "mm"
    })
    rain = @nea.rainfall(date: Date.new(2026, 12, 9))

    request = @requests.sole
    assert_equal [ "api-open.data.gov.sg", "/v2/real-time/api/rainfall", "date=2026-12-09" ], [ request.uri.host, request.uri.path, request.uri.query ]
    assert_nil request["x-api-key"]
    assert_equal({ "stations" => { "S218" => [ 1.36491, 103.75065 ], "S50" => [ 1.3337, 103.7768 ] },
                   "readings" => [ { "at" => "2026-12-09T01:30:00+08:00", "mm" => { "S218" => 0, "S50" => 0.4 } } ] }, rain)
  end

  test "a key is sent when there is one" do
    nea = Rain::Nea.new(api_key: "the-key", http: method(:answer))
    @replies << reply(200, code: 0, data: { stations: [], readings: [] })
    nea.rainfall(date: Date.new(2026, 12, 9))
    assert_equal "the-key", @requests.sole["x-api-key"]
  end

  test "a refusal, an unreadable answer or an answer without data is Unavailable" do
    @replies << reply(429, code: 4, errorMsg: "Too many requests")
    assert_raises(Rain::Unavailable) { @nea.rainfall(date: Date.new(2026, 12, 9)) }
    @replies << reply(200, "<html>")
    assert_raises(Rain::Unavailable) { @nea.rainfall(date: Date.new(2026, 12, 9)) }
    @replies << reply(200, code: 0, data: nil)
    assert_raises(Rain::Unavailable) { @nea.rainfall(date: Date.new(2026, 12, 9)) }
  end

  test "the 2-hour forecast gives each area's words and where the area is" do
    @replies << reply(200, code: 0, data: {
      area_metadata: [ { name: "Ang Mo Kio", label_location: { latitude: 1.375, longitude: 103.839 } },
                       { name: "Bedok", label_location: { latitude: 1.321, longitude: 103.924 } },
                       { name: "Nowhere", label_location: { latitude: 1.3, longitude: 103.8 } } ],
      items: [ { update_timestamp: "2026-12-09T01:36:40+08:00", timestamp: "2026-12-09T01:30:00+08:00",
                 valid_period: { start: "2026-12-09T01:30:00+08:00", end: "2026-12-09T03:30:00+08:00", text: "1.30 am to 3.30 am" },
                 forecasts: [ { area: "Ang Mo Kio", forecast: "Partly Cloudy (Night)" }, { area: "Bedok", forecast: "Showers" } ] } ]
    })
    assert_equal({ "from" => "2026-12-09T01:30:00+08:00", "to" => "2026-12-09T03:30:00+08:00",
                   "areas" => [ { "name" => "Ang Mo Kio", "latitude" => 1.375, "longitude" => 103.839, "words" => "Partly Cloudy (Night)" },
                                { "name" => "Bedok", "latitude" => 1.321, "longitude" => 103.924, "words" => "Showers" } ] }, @nea.two_hour)
    assert_equal "/v2/real-time/api/two-hr-forecast", @requests.sole.uri.path
  end

  test "the 24-hour forecast gives each region's words for each part of the day" do
    regions = ->(words) { %w[central east north south west].index_with { { code: "XX", text: words } } }
    @replies << reply(200, code: 0, data: { records: [ {
      date: "2026-12-08", updatedTimestamp: "2026-12-08T23:41:19+08:00",
      general: { forecast: { code: "TL", text: "Thundery Showers" } },
      periods: [
        { timePeriod: { start: "2026-12-09T00:00:00+08:00", end: "2026-12-09T06:00:00+08:00", text: "Midnight to 6 am 09 Dec" },
          regions: regions.("Partly Cloudy (Night)") },
        { timePeriod: { start: "2026-12-09T06:00:00+08:00", end: "2026-12-09T12:00:00+08:00", text: "6 am to Midday 09 Dec" },
          regions: regions.("Thundery Showers") }
      ]
    } ] })
    day = @nea.twenty_four_hour
    assert_equal "/v2/real-time/api/twenty-four-hr-forecast", @requests.sole.uri.path
    assert_equal [ [ "2026-12-09T00:00:00+08:00", "2026-12-09T06:00:00+08:00" ], [ "2026-12-09T06:00:00+08:00", "2026-12-09T12:00:00+08:00" ] ],
                 day["periods"].map { _1.values_at("from", "to") }
    assert_equal "Thundery Showers", day["periods"].last["regions"]["north"]
    assert_equal %w[central east north south west], day["periods"].first["regions"].keys
  end

  test "a forecast with nothing in it, or in a shape HiCoach doesn't know, is Unavailable" do
    @replies << reply(200, code: 0, data: { items: [], area_metadata: [] })
    assert_raises(Rain::Unavailable) { @nea.two_hour }
    @replies << reply(200, code: 0, data: { items: "soon", area_metadata: [ 1 ] })
    assert_raises(Rain::Unavailable) { @nea.two_hour }
    @replies << reply(200, code: 0, data: { records: [] })
    assert_raises(Rain::Unavailable) { @nea.twenty_four_hour }
    @replies << reply(200, code: 0, data: { records: [ { periods: [ { timePeriod: "today", regions: { north: "Rain" } } ] } ] })
    assert_raises(Rain::Unavailable) { @nea.twenty_four_hour }
  end
end
