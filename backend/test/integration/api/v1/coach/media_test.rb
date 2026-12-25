require "test_helper"

# The coach's photo and showcase video (slice 6): an upload link, the file sent straight to the
# bucket (MediaStore::Fake stands in for it), then attached, replaced or taken down.
class CoachMediaApiTest < ActionDispatch::IntegrationTest
  def body = response.parsed_body
  def error_code = body.dig("error", "code")
  def coach = coach_profiles(:new_coach)

  setup { @store = MediaStore.current = MediaStore::Fake.new }
  teardown { MediaStore.current = MediaStore::Fake.new }

  def start(kind, content_type, byte_size)
    post "/api/v1/coach/media/uploads", params: { kind: kind, content_type: content_type, byte_size: byte_size },
                                        headers: auth(:new_coach), as: :json
  end

  def attach(kind, key)
    put "/api/v1/coach/media/#{kind}", params: { key: key }, headers: auth(:new_coach), as: :json
  end

  # Asks for a link, "uploads" the file and attaches it; answers the key.
  def upload(kind, content_type, byte_size)
    start(kind, content_type, byte_size)
    key = body.fetch("key")
    @store.put(key, byte_size: byte_size, content_type: content_type)
    attach(kind, key)
    assert_response :ok
    key
  end

  test "a photo: a link to upload it, then attached and shown at once" do
    get "/api/v1/coach/media", headers: auth(:new_coach)
    assert_response :ok
    assert_equal [ nil, nil ], body.values_at("photo", "video")

    start("photo", "image/jpeg", 2_000_000)
    assert_response :created
    assert_matches_example "coach_media_upload.json", body
    key = body["key"]
    assert_match %r{\Acoaches/#{coach.id}/photo/\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\.jpg\z}, key
    assert_equal({ "Content-Type" => "image/jpeg", "x-goog-content-length-range" => "0,10485760", "x-goog-if-generation-match" => "0" }, body["headers"])

    attach("photo", key)
    assert_equal [ 409, "media_missing", "The upload didn't arrive. Try again." ], [ response.status, error_code, body.dig("error", "message") ]

    @store.put(key, byte_size: 2_000_000, content_type: "image/jpeg")
    attach("photo", key)
    assert_response :ok
    assert_equal "https://storage.example.test/#{key}?expires_in=21600", body.dig("photo", "url")
    assert_nil body["video"]
    assert_equal key, coach.reload.photo_key
    assert_equal body.dig("photo", "url"), coach.photo_link
  end

  test "a new photo replaces the old one, which is deleted, and removing takes it down" do
    first = upload("photo", "image/png", 500_000)
    second = upload("photo", "image/heic", 800_000)
    assert_equal second, coach.reload.photo_key
    assert_equal [ first ], @store.deleted

    delete "/api/v1/coach/media/photo", headers: auth(:new_coach)
    assert_response :ok
    assert_nil body["photo"]
    assert_nil coach.reload.photo_key
    assert_equal [ first, second ], @store.deleted
  end

  test "the set-up step needs a photo, and a video only if the coach wants one" do
    upload("photo", "image/jpeg", 1_000)
    get "/api/v1/coach/setup", headers: auth(:new_coach)
    step = body["steps"].find { _1["key"] == "photo_video" }
    assert_equal [ "Photo added. You can add a video at any time.", true ], step.values_at("line", "done")

    key = upload("video", "video/quicktime", 90_000_000)
    assert_equal({ "url" => "https://storage.example.test/#{key}?expires_in=21600", "content_type" => "video/quicktime" }, body["video"])
    get "/api/v1/coach/setup", headers: auth(:new_coach)
    step = body["steps"].find { _1["key"] == "photo_video" }
    assert_equal [ "Photo and video added", true ], step.values_at("line", "done")

    get "/api/v1/coach/media", headers: auth(:new_coach)
    assert_matches_example "coach_media.json", body
  end

  test "a file of the wrong type or too big, another coach's file, and an unknown kind are refused" do
    start("photo", "image/gif", 1_000)
    assert_equal [ 422, "media_type", "Pick a JPG, PNG or HEIC photo." ], [ response.status, error_code, body.dig("error", "message") ]
    start("video", "video/mp4", 100.megabytes + 1)
    assert_equal [ 422, "media_size", "A video can be up to 100 MB." ], [ response.status, error_code, body.dig("error", "message") ]
    start("video", "video/mp4", 0)
    assert_equal "media_size", error_code
    start("audio", "audio/mpeg", 1_000)
    assert_equal [ 422, "media_kind" ], [ response.status, error_code ]

    other = "coaches/#{coach_profiles(:daniel).id}/photo/x.jpg"
    @store.put(other, byte_size: 1_000, content_type: "image/jpeg")
    attach("photo", other)
    assert_equal [ 409, "media_missing" ], [ response.status, error_code ]

    # A file whose type isn't what the link was for is deleted and refused.
    start("video", "video/mp4", 1_000)
    key = body["key"]
    @store.put(key, byte_size: 1_000, content_type: "text/html")
    attach("video", key)
    assert_equal [ 422, "media_type", "Pick an MP4 or MOV video." ], [ response.status, error_code, body.dig("error", "message") ]
    assert_includes @store.deleted, key
    assert_nil coach.reload.video_key

    # So is one sent as a video whose bytes are a page.
    start("video", "video/mp4", 1_000)
    key = body["key"]
    @store.put(key, byte_size: 1_000, content_type: "video/mp4", start: "<html><body>".b)
    attach("video", key)
    assert_equal [ 422, "media_type" ], [ response.status, error_code ]
    assert_includes @store.deleted, key
    assert_nil coach.reload.video_key
  end

  test "with no store, uploads say they aren't working" do
    MediaStore.current = nil
    start("photo", "image/jpeg", 1_000)
    assert_equal [ 503, "media_unavailable", "Uploads aren't working right now. Try again soon." ],
                 [ response.status, error_code, body.dig("error", "message") ]
    get "/api/v1/coach/media", headers: auth(:new_coach)
    assert_response :ok
  end
end
