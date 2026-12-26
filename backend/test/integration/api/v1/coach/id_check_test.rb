require "test_helper"

# The pictures of a coach's ID in the app (Coach::IdPictures; D132, Joshua, 26 Dec 2026).
class CoachIdCheckApiTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/coach/id_check".freeze

  def body = response.parsed_body
  def mei = coach_profiles(:mei)

  setup do
    travel_to t("2026-12-12 08:45")
    @store = MediaStore.current = MediaStore::Fake.new
    @mei = auth(:other_coach)
  end
  teardown { MediaStore.current = MediaStore::Fake.new }

  def upload(side, headers = @mei)
    post "#{PATH}/files", params: { side: side, content_type: "image/jpeg", byte_size: 9000 }, headers: headers, as: :json
    assert_response :created
    @store.put(IdPicture.find(body["id"]).key, byte_size: 9000, content_type: "image/jpeg")
    body["id"]
  end

  test "the screen, a link for each side, and sending both" do
    with_payments { get PATH, headers: @mei }
    assert_response :ok
    assert_matches_example "coach_id_check.json", body
    assert_equal [ "send", "We check who you are before your first payout. This helps prevent fraud and money laundering." ], [ body["state"], body["lines"].first ]

    front = upload("front")
    assert_matches_example "coach_id_check_upload.json", body
    2.times { put PATH, params: { file_ids: [ front, @back ||= upload("back") ] }, headers: @mei, as: :json }
    assert_response :ok
    assert_equal [ "waiting", [], [ Coach::IdPictures::SENT ] ], body.values_at("state", "sides", "lines")

    get "/api/v1/coach/settings", headers: @mei
    assert_equal({ "title" => "Your ID is being checked", "line" => Coach::IdPictures::SENT, "button" => "Open" }, body["id_check"])
    # Nothing the app reads opens a picture.
    assert_no_match(/#{IdPicture.pluck(:key).join("|")}/, body.to_json)
  end

  test "what is refused, and with which code" do
    post "#{PATH}/files", params: { side: "front", content_type: "text/html", byte_size: 10 }, headers: @mei, as: :json
    assert_equal [ 422, "file_type" ], [ response.status, body.dig("error", "code") ]
    put PATH, params: { file_ids: [ SecureRandom.uuid ] }, headers: @mei, as: :json
    assert_equal [ 409, "media_missing" ], [ response.status, body.dig("error", "code") ]
    MediaStore.stub(:for_ids, nil) { post "#{PATH}/files", params: { side: "front", content_type: "image/jpeg", byte_size: 10 }, headers: @mei, as: :json }
    assert_equal [ 503, "media_unavailable" ], [ response.status, body.dig("error", "code") ]
  end

  test "only a coach, and only with their own pictures" do
    daniels = upload("front", auth(:daniel))
    put PATH, params: { file_ids: [ daniels, upload("back") ] }, headers: @mei, as: :json
    assert_equal "media_missing", body.dig("error", "code")
    get PATH, headers: auth(:lisa)
    assert_response :forbidden
    get PATH
    assert_response :unauthorized
  end
end
