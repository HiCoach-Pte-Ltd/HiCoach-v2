require "test_helper"

# What HiCoach sends OpenWeather and how it reads the answer. No request leaves the test: http is a
# list of prepared answers.
class RainOpenWeatherTest < ActiveSupport::TestCase
  setup do
    @requests = []
    @replies = []
    @open_weather = Rain::OpenWeather.new(api_key: "the-key", http: method(:answer))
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

  test "the forecast is asked for the place, rounded, and read as blocks with a chance from 0 to 100" do
    eight = Time.utc(2026, 12, 12, 0).to_i # 8:00 am in Singapore
    @replies << reply(200, cod: "200", cnt: 3, list: [
      { dt: eight, pop: 0.6, weather: [ { main: "Rain" } ] },
      { dt: eight + 3.hours.to_i, pop: 0, weather: [ { main: "Clouds" } ] },
      { dt: eight + 6.hours.to_i, pop: 1 }
    ])
    blocks = @open_weather.forecast(BigDecimal("1.312901"), BigDecimal("103.850116"))

    request = @requests.sole
    assert_equal "GET", request.method
    assert_equal [ "api.openweathermap.org", "/data/2.5/forecast" ], [ request.uri.host, request.uri.path ]
    assert_equal({ "lat" => "1.313", "lon" => "103.85", "cnt" => "16", "appid" => "the-key" }, Rack::Utils.parse_query(request.uri.query))
    assert_equal [ [ t("2026-12-12 08:00"), 60 ], [ t("2026-12-12 11:00"), 0 ], [ t("2026-12-12 14:00"), 100 ] ],
                 blocks.map { [ _1.at, _1.chance ] }
  end

  test "an entry without a time or a chance is left out" do
    @replies << reply(200, list: [ { dt: 1_797_033_600 }, { pop: 0.4 }, "nonsense", { dt: 1_797_033_600, pop: 0.26 } ])
    assert_equal [ 26 ], @open_weather.forecast(1.3, 103.8).map(&:chance)
  end

  test "a refusal or an unreadable answer is Unavailable, and the message never holds the key" do
    @replies << reply(401, cod: 401, message: "Invalid API key.")
    error = assert_raises(Rain::Unavailable) { @open_weather.forecast(1.3, 103.8) }
    assert_equal "OpenWeather answered 401", error.message

    @replies << reply(429, cod: 429)
    assert_raises(Rain::Unavailable) { @open_weather.forecast(1.3, 103.8) }
    @replies << reply(200, "<html>")
    assert_raises(Rain::Unavailable) { @open_weather.forecast(1.3, 103.8) }
    @replies << reply(200, "[]")
    assert_raises(Rain::Unavailable) { @open_weather.forecast(1.3, 103.8) }
  end

  test "the chance of rain is off without a key" do
    assert_nil Rain.forecaster
    assert_nil Rain.nea, "NEA's feeds are read in production only"
    assert_not Rain.on?
    with_rain { assert Rain.on? }
  end
end
