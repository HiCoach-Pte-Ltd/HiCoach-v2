require "test_helper"

# What HiCoach sends Apple to end a Sign in with Apple, and how it reads the answers. No request leaves the test:
# http is a list of prepared answers, and the key is made here.
class Identity::AppleClientTest < ActiveSupport::TestCase
  NAMES = %w[APPLE_TEAM_ID APPLE_SIGN_IN_KEY_ID APPLE_SIGN_IN_KEY].freeze

  setup do
    @key = OpenSSL::PKey::EC.generate("prime256v1")
    @requests = []
    @replies = []
    @apple = Identity::AppleClient.new(team_id: "TEAM123456", key_id: "KEY1234567", key: @key, http: method(:answer))
  end

  def answer(request)
    @requests << request
    @replies.shift || flunk("a request nobody expected: #{request.path}")
  end

  def reply(code, body = "")
    response = Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s).new("1.1", code.to_s, "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, body.is_a?(String) ? body : body.to_json)
    @replies << response
  end

  def sent = @requests.last.then { |r| [ r.method, r.uri.to_s, URI.decode_www_form(r.body).to_h ] }

  def from_env(**values)
    before = ENV.to_h.slice(*NAMES)
    NAMES.each { ENV[_1] = values[_1.to_sym] }
    Identity::AppleClient.from_env
  ensure
    NAMES.each { ENV[_1] = before[_1] }
  end

  test "a sign-in's code is traded for its refresh token, with the return address only when there was one" do
    freeze_time
    reply(200, access_token: "acc", token_type: "Bearer", expires_in: 3600, refresh_token: "ref", id_token: "idt")
    assert_equal "ref", @apple.refresh_token(client_id: "app.hicoach.web", code: "the-code", redirect_uri: "https://hicoach.app/auth/apple")
    verb, url, form = sent
    assert_equal [ "POST", "https://appleid.apple.com/auth/token" ], [ verb, url ]
    assert_equal({ "client_id" => "app.hicoach.web", "code" => "the-code", "grant_type" => "authorization_code",
                   "redirect_uri" => "https://hicoach.app/auth/apple" }, form.except("client_secret"))

    # The client secret, as Apple's "Creating a client secret" has it.
    claims, header = JWT.decode(form["client_secret"], @key, true, algorithm: "ES256")
    assert_equal({ "alg" => "ES256", "kid" => "KEY1234567" }, header.slice("alg", "kid"))
    assert_equal({ "iss" => "TEAM123456", "iat" => Time.current.to_i, "exp" => 5.minutes.from_now.to_i,
                   "aud" => "https://appleid.apple.com", "sub" => "app.hicoach.web" }, claims)

    reply(200, refresh_token: "ref-2")
    @apple.refresh_token(client_id: "com.app.hiCoach", code: "c", redirect_uri: nil)
    assert_not sent.last.key?("redirect_uri")
  end

  test "ending a sign-in sends its token; Apple's empty 200 is a yes" do
    reply(200)
    @apple.revoke(client_id: "com.app.hiCoach", refresh_token: "ref")
    verb, url, form = sent
    assert_equal [ "POST", "https://appleid.apple.com/auth/revoke" ], [ verb, url ]
    assert_equal({ "client_id" => "com.app.hiCoach", "token" => "ref", "token_type_hint" => "refresh_token" }, form.except("client_secret"))
  end

  test "a refusal says Apple's word for it, and an answer that can't be read is Apple being unavailable" do
    reply(400, error: "invalid_client")
    error = assert_raises(Identity::AppleLinks::Unavailable) { @apple.revoke(client_id: "c", refresh_token: "ref") }
    assert_equal "Apple answered 400 invalid_client", error.message
    reply(503, "<html>")
    assert_raises(Identity::AppleLinks::Unavailable) { @apple.revoke(client_id: "c", refresh_token: "ref") }
    [ "oops", { access_token: "acc" } ].each do |body|
      reply(200, body)
      assert_raises(Identity::AppleLinks::Unavailable) { @apple.refresh_token(client_id: "c", code: "x", redirect_uri: nil) }
    end
  end

  test "off unless the team, the key's id and a readable key are all set; a key pasted on one line is read" do
    pem = @key.to_pem
    all = { APPLE_TEAM_ID: "TEAM123456", APPLE_SIGN_IN_KEY_ID: "KEY1234567", APPLE_SIGN_IN_KEY: pem }
    assert from_env(**all)
    assert from_env(**all, APPLE_SIGN_IN_KEY: pem.gsub("\n", "\\n"))
    all.each_key { assert_nil from_env(**all, _1 => " ") }
    assert_nil from_env(**all, APPLE_SIGN_IN_KEY: "not a key")
  end
end
