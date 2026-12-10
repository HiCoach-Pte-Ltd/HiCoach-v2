require "test_helper"

# What HiCoach sends Google's Routes API and how it reads the answers. No request leaves the test:
# http is a list of prepared answers.
class TripsGoogleTest < ActiveSupport::TestCase
  setup do
    @requests = []
    @replies = []
    @google = Trips::Google.new(api_key: "the-key", http: method(:answer))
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

  test "the driving route between two place ids is asked for, its distance and time only, with no live traffic" do
    @replies << reply(200, routes: [ { distanceMeters: 7234, duration: "754s" } ])
    assert_equal Trips::Route.new(metres: 7234, seconds: 754), @google.route("ChIJhome", "ChIJcourt")

    request = @requests.sole
    assert_equal "POST", request.method
    assert_equal "routes.googleapis.com", request.uri.host
    assert_equal "/directions/v2:computeRoutes", request.uri.path
    assert_nil request.uri.query, "the key never goes into the address"
    assert_equal "the-key", request["X-Goog-Api-Key"]
    assert_equal "routes.distanceMeters,routes.duration", request["X-Goog-FieldMask"]
    assert_equal({ "origin" => { "placeId" => "ChIJhome" }, "destination" => { "placeId" => "ChIJcourt" },
                   "travelMode" => "DRIVE", "routingPreference" => "TRAFFIC_UNAWARE" }, JSON.parse(request.body))
  end

  test "no route is nil, and a route with no distance is 0 metres" do
    @replies << reply(200, {}) << reply(200, routes: []) << reply(200, routes: [ {} ])
    assert_nil @google.route("a", "b")
    assert_nil @google.route("a", "b")
    assert_equal Trips::Route.new(metres: 0, seconds: 0), @google.route("a", "b")
  end

  test "a refusal, an unreadable answer and a distance that isn't a number are all Unavailable, without Google's body" do
    @replies << reply(403, error: { status: "PERMISSION_DENIED", message: "secret words" })
    error = assert_raises(Trips::Unavailable) { @google.route("a", "b") }
    assert_equal "Google answered 403 PERMISSION_DENIED", error.message

    @replies << reply(200, "<html>") << reply(200, routes: [ { distanceMeters: "far" } ])
    assert_raises(Trips::Unavailable) { @google.route("a", "b") }
    assert_raises(Trips::Unavailable) { @google.route("a", "b") }
  end
end
