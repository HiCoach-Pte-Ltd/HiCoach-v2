require "test_helper"

# What HiCoach sends Google's Places API and how it reads the answers. No request leaves the test:
# http is a list of prepared answers.
class PlacesGoogleTest < ActiveSupport::TestCase
  setup do
    @requests = []
    @replies = []
    @google = Places::Google.new(api_key: "the-key", http: method(:answer))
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

  def prediction(id, name, address = nil)
    format = { mainText: { text: name } }
    format[:secondaryText] = { text: address } if address
    { placePrediction: { place: "places/#{id}", placeId: id, text: { text: [ name, address ].compact.join(", ") },
                         structuredFormat: format } }
  end

  test "suggestions are asked for Singapore, in English, with the key in a header" do
    @replies << reply(200, suggestions: [ prediction("ChIJ1", "Kallang Tennis Centre", "52 Stadium Rd, Singapore") ])
    found = @google.suggest("kallang ten", session: "0b6f2f7e-51c7-4a36-9d7a-0d2f3b5a9c11")

    request = @requests.sole
    assert_equal "POST", request.method
    assert_equal "places.googleapis.com", request.uri.host
    assert_equal "/v1/places:autocomplete", request.uri.path
    assert_nil request.uri.query, "the key never goes into the address"
    assert_equal "the-key", request["X-Goog-Api-Key"]
    assert_equal({ "input" => "kallang ten", "includedRegionCodes" => [ "sg" ], "languageCode" => "en",
                   "sessionToken" => "0b6f2f7e-51c7-4a36-9d7a-0d2f3b5a9c11" }, JSON.parse(request.body))
    assert_equal [ Places::Suggestion.new(google_place_id: "ChIJ1", name: "Kallang Tennis Centre",
                                          address: "52 Stadium Rd, Singapore") ], found
  end

  test "without a session none is sent" do
    @replies << reply(200, {})
    assert_equal [], @google.suggest("kallang")
    assert_not JSON.parse(@requests.sole.body).key?("sessionToken")
  end

  test "a suggestion without an address keeps its name; one without an id or a name is left out" do
    @replies << reply(200, suggestions: [
      prediction("ChIJ1", "Singapore"),
      { queryPrediction: { text: { text: "tennis near me" } } },
      { placePrediction: { placeId: "", structuredFormat: { mainText: { text: "No id" } } } },
      { placePrediction: { placeId: "ChIJ2", text: { text: "Only the whole text" } } },
      { placePrediction: { placeId: "ChIJ3" } }
    ])
    assert_equal [ [ "ChIJ1", "Singapore", nil ], [ "ChIJ2", "Only the whole text", nil ] ],
                 @google.suggest("sing").map { [ _1.google_place_id, _1.name, _1.address ] }
  end

  test "a place's details ask only for its id, position and address, and close the search's session" do
    @replies << reply(200, id: "ChIJ1", formattedAddress: "52 Stadium Rd, Singapore 397724",
                           location: { latitude: 1.306412, longitude: 103.874508 })
    details = @google.details("ChIJ1", session: "abc-123")

    request = @requests.sole
    assert_equal "GET", request.method
    assert_equal "/v1/places/ChIJ1", request.uri.path
    assert_equal "sessionToken=abc-123", request.uri.query
    assert_equal "id,location,formattedAddress", request["X-Goog-FieldMask"]
    assert_equal "the-key", request["X-Goog-Api-Key"]
    assert_equal Places::Details.new(google_place_id: "ChIJ1", address: "52 Stadium Rd, Singapore 397724",
                                     latitude: 1.306412, longitude: 103.874508), details
  end

  test "details without a session send none" do
    @replies << reply(200, id: "ChIJ1", location: { latitude: 1.3, longitude: 103.8 })
    details = @google.details("ChIJ1")
    assert_nil @requests.sole.uri.query
    assert_nil details.address
  end

  test "an id that couldn't be Google's is never sent" do
    assert_raises(Places::NotFound) { @google.details("../v1/other") }
    assert_raises(Places::NotFound) { @google.details("") }
    assert_empty @requests
  end

  test "a place Google doesn't know is not found" do
    @replies << reply(404, error: { code: 404, message: "Place not found: the-key", status: "NOT_FOUND" })
    assert_raises(Places::NotFound) { @google.details("ChIJgone") }
  end

  test "a place without a position is no use" do
    @replies << reply(200, id: "ChIJ1", formattedAddress: "Somewhere")
    assert_raises(Places::Unavailable) { @google.details("ChIJ1") }
  end

  test "a refusal says Google's status word and nothing from the body" do
    @replies << reply(403, error: { code: 403, message: "API key the-key is not allowed", status: "PERMISSION_DENIED" })
    error = assert_raises(Places::Unavailable) { @google.suggest("kallang") }
    assert_equal "Google answered 403 PERMISSION_DENIED", error.message
  end

  test "an answer that isn't JSON is unavailable" do
    @replies << reply(502, "<html>Bad gateway</html>")
    error = assert_raises(Places::Unavailable) { @google.suggest("kallang") }
    assert_equal "Google answered 502 with something unreadable", error.message
  end
end
