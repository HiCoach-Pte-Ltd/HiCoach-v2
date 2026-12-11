require "test_helper"

# How HiCoach reads NEA's rain readings on data.gov.sg. The answers are cut-down copies of what the feeds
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

  test "NEA's forecasts in words aren't read (Joshua, 9 Dec 2026)" do
    assert_not_respond_to @nea, :two_hour
    assert_not_respond_to @nea, :twenty_four_hour
  end
end
