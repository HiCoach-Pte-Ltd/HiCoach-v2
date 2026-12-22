require "test_helper"
require "minitest/mock"

# Searching for a lesson's place and saving the one picked (spec, "Lesson places from Google Maps, 8 Dec 2026").
class PlacesApiTest < ActionDispatch::IntegrationTest
  def example(name) = JSON.parse(Rails.root.join("..", "docs", "api", "examples", name).read)
  def error = response.parsed_body["error"]

  test "the search example is exactly what the endpoint returns" do
    with_places do
      get "/api/v1/places", params: { q: "kallang", session: "0b6f2f7e-51c7-4a36-9d7a-0d2f3b5a9c11" }, headers: auth(:daniel)
      assert_response :ok
      # A ticket is signed and runs out, so it differs each time: it reads back as its suggestion.
      body = response.parsed_body
      tickets = body["suggestions"].map { _1.delete("ticket") }
      assert_equal "ChIJkallang01", Places::Ticket.read(tickets.first).google_place_id
      assert_equal example("places.json").tap { |e| e["suggestions"].each { _1.delete("ticket") } }, body
    end
  end

  test "the session reaches Google, and a student may search too" do
    with_places do |google|
      get "/api/v1/places", params: { q: "farrer", session: "abc-123" }, headers: auth(:lisa)
      assert_response :ok
      assert_equal [ "Farrer Park Tennis Centre" ], response.parsed_body["suggestions"].map { _1["name"] }
      assert_equal [ [ "farrer", "abc-123" ] ], google.searches
    end
  end

  test "the words typed go in the body, and count with the searches of an app that still puts them in the address" do
    store = ActiveSupport::Cache::MemoryStore.new
    travel_to t("2026-12-12 08:45")
    headers = auth(:lisa)
    with_places do |google|
      ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
        post "/api/v1/places/search", params: { q: "farrer", session: "abc-123" }, headers: headers, as: :json
        assert_response :ok
        assert_equal [ "Farrer Park Tennis Centre" ], response.parsed_body["suggestions"].map { _1["name"] }
        assert_equal [ [ "farrer", "abc-123" ] ], google.searches

        29.times { get "/api/v1/places", params: { q: "farrer" }, headers: headers }
        assert_response :ok
        post "/api/v1/places/search", params: { q: "farrer" }, headers: headers, as: :json
        assert_response :too_many_requests
      end
    end
  end

  test "under three letters there are no suggestions and Google isn't asked" do
    with_places do |google|
      [ nil, "", "ka", "  k  " ].each do |typed|
        get "/api/v1/places", params: { q: typed }.compact, headers: auth(:daniel)
        assert_response :ok
        assert_equal({ "suggestions" => [], "recent" => [], "credit" => "Google Maps", "min_letters" => 3 }, response.parsed_body)
      end
      assert_empty google.searches
    end
  end

  test "picking a place saves it and answers as the example" do
    with_places do |google|
      post "/api/v1/places", params: { google_place_id: "ChIJkallang01", session: "abc-123" }, headers: auth(:daniel), as: :json
      assert_response :ok
      place = Place.sole
      assert_matches_example "place.json", response.parsed_body
      assert_equal({ "place" => { "id" => place.id, "address" => "Kallang Tennis Centre, 52 Stadium Rd, Singapore" } },
                   response.parsed_body)
      assert_equal [ [ "ChIJkallang01", "abc-123" ] ], google.lookups

      post "/api/v1/places", params: { google_place_id: "ChIJkallang01" }, headers: auth(:lisa), as: :json
      assert_response :ok
      assert_equal place.id, response.parsed_body.dig("place", "id")
      assert_equal 1, google.lookups.size, "a place already saved asks Google nothing"
    end
  end

  test "a place Google doesn't know is not found; a missing id is a bad request" do
    with_places do
      post "/api/v1/places", params: { google_place_id: "ChIJnobody" }, headers: auth(:daniel), as: :json
      assert_response :not_found
      assert_equal({ "code" => "not_found", "message" => "That place couldn't be found. Search for it again." }, error)

      post "/api/v1/places", params: {}, headers: auth(:daniel), as: :json
      assert_response :bad_request
      assert_equal 0, Place.count
    end
  end

  test "when Google can't be reached the answer says so" do
    with_places do |google|
      google.down = true
      get "/api/v1/places", params: { q: "kallang" }, headers: auth(:daniel)
      assert_response :service_unavailable
      assert_equal({ "code" => "places_unavailable", "message" => "Place search isn't working right now. Type the place instead." }, error)

      post "/api/v1/places", params: { google_place_id: "ChIJkallang01" }, headers: auth(:daniel), as: :json
      assert_response :service_unavailable
      assert_equal "places_unavailable", error["code"]
    end
  end

  test "without a key place search is off" do
    get "/api/v1/places", params: { q: "kallang" }, headers: auth(:daniel)
    assert_response :service_unavailable
    assert_equal "places_unavailable", error["code"]
    post "/api/v1/places", params: { google_place_id: "ChIJkallang01" }, headers: auth(:daniel), as: :json
    assert_response :service_unavailable
  end

  test "signed out, nothing is searched or saved" do
    with_places do |google|
      get "/api/v1/places", params: { q: "kallang" }
      assert_response :unauthorized
      post "/api/v1/places", params: { google_place_id: "ChIJkallang01" }, as: :json
      assert_response :unauthorized
      assert_empty google.searches
      assert_empty google.lookups
    end
  end
end
