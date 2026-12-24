require "test_helper"

# MediaStore::Gcs#write (slice 11, piece 10's banners): the request it sends to Cloud Storage's simple upload. The
# bucket itself is never reached from tests.
class MediaStoreGcsTest < ActiveSupport::TestCase
  Credentials = Struct.new(:token) do
    def apply(headers) = headers.merge(authorization: "Bearer #{token}")
  end

  # Answers every request with `response` and keeps the last one sent.
  class Http
    attr_reader :sent

    def initialize(response) = @response = response
    def request(request)
      @sent = request
      @response
    end
  end

  def gcs = MediaStore::Gcs.new(bucket: "hicoach-media", signer: "backend@example.iam.gserviceaccount.com")

  def write_with(response)
    http = Http.new(response)
    store = gcs
    store.stub(:credentials, Credentials.new("t0k")) do
      Net::HTTP.stub(:start, ->(*, **, &block) { block.call(http) }) do
        store.write("banners/a b.png", "\x89PNG".b, content_type: "image/png")
      end
    end
    http.sent
  end

  test "write posts the file to the bucket's upload address, with its type and the backend's token" do
    sent = write_with(Net::HTTPOK.new("1.1", "200", "OK"))
    assert_equal "POST", sent.method
    assert_equal "https://storage.googleapis.com/upload/storage/v1/b/hicoach-media/o?uploadType=media&name=banners%2Fa%20b.png", sent.uri.to_s
    assert_equal [ "image/png", "Bearer t0k", "\x89PNG".b ], [ sent["Content-Type"], sent["Authorization"], sent.body ]
  end

  test "an upload link is for one file: it is signed with, and asks for, 'only if nothing is there yet'" do
    store = gcs
    ticket = store.stub(:sign, "signature") { store.upload("disagreements/1/a.jpg", content_type: "image/jpeg", max_bytes: 10, expires_in: 15.minutes) }

    assert_equal({ "Content-Type" => "image/jpeg", "x-goog-content-length-range" => "0,10", "x-goog-if-generation-match" => "0" }, ticket[:headers])
    assert_includes ticket[:url], "X-Goog-SignedHeaders=content-type%3Bhost%3Bx-goog-content-length-range%3Bx-goog-if-generation-match&"
  end

  def start_with(response)
    http = Http.new(response)
    store = gcs
    result = store.stub(:credentials, Credentials.new("t0k")) do
      Net::HTTP.stub(:start, ->(*, **, &block) { block.call(http) }) { store.start("disagreements/1/a.jpg", 3) }
    end
    [ result, http.sent ]
  end

  def answer(response, body)
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, body)
    response
  end

  test "start asks the bucket for only the file's first bytes" do
    result, sent = start_with(answer(Net::HTTPPartialContent.new("1.1", "206", "Partial Content"), "\xFF\xD8\xFF".b))
    assert_equal "https://storage.googleapis.com/storage/v1/b/hicoach-media/o/disagreements%2F1%2Fa.jpg?alt=media", sent.uri.to_s
    assert_equal [ "GET", "bytes=0-2", "Bearer t0k" ], [ sent.method, sent["Range"], sent["Authorization"] ]
    assert_equal "\xFF\xD8\xFF".b, result
  end

  test "start is nil for a file the bucket doesn't have" do
    assert_nil start_with(answer(Net::HTTPNotFound.new("1.1", "404", "Not Found"), "")).first
  end

  test "a refusal from the bucket is Unavailable" do
    response = Net::HTTPForbidden.new("1.1", "403", "Forbidden")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, "no")
    assert_raises(MediaStore::Unavailable) { write_with(response) }
  end

  test "without a Google login the bucket is Unavailable, so a page shows without its photos" do
    GoogleLogin.stub(:credentials, ->(_) { raise Google::Auth::InitializationError, "not found" }) do
      assert_raises(MediaStore::Unavailable) { gcs.read_url("coaches/1/a.jpg", expires_in: 1.hour) }
    end
  end
end
