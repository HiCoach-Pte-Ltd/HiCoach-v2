require "test_helper"
require "minitest/mock"

class Identity::AppleTokenTest < ActiveSupport::TestCase
  CLIENT_ID = "com.app.hiCoach".freeze

  setup do
    @key = OpenSSL::PKey::RSA.generate(2048)
    @jwks = { "keys" => [ JWT::JWK.new(@key.public_key, kid: "a1").export.transform_keys(&:to_s) ] }
    @old_ids = ENV["APPLE_CLIENT_IDS"]
    ENV["APPLE_CLIENT_IDS"] = "com.example.web,#{CLIENT_ID}"
  end

  teardown { ENV["APPLE_CLIENT_IDS"] = @old_ids }

  def token(overrides = {}, signing_key = @key, alg = "RS256")
    claims = { "iss" => "https://appleid.apple.com", "aud" => CLIENT_ID, "sub" => "a-123", "email" => "x@privaterelay.appleid.com",
               "email_verified" => "true", "exp" => 1.hour.from_now.to_i, "iat" => Time.now.to_i }.merge(overrides)
    JWT.encode(claims, signing_key, alg, { kid: "a1" })
  end

  def verify(token, jwks: @jwks)
    Identity::AppleToken.stub(:jwks, ->(force: false) { jwks }) { Identity::AppleToken.verify(token) }
  end

  test "accepts a token whose audience is one of APPLE_CLIENT_IDS" do
    assert_equal({ uid: "a-123", email: "x@privaterelay.appleid.com", client_id: CLIENT_ID }, verify(token))
  end

  test "email is nil when Apple leaves it out" do
    assert_equal({ uid: "a-123", email: nil, client_id: CLIENT_ID }, verify(token("email" => nil, "email_verified" => nil)))
  end

  test "rejects a token whose audience is not in APPLE_CLIENT_IDS" do
    assert_raises(Identity::InvalidToken) { verify(token("aud" => "com.someone.else")) }
  end

  test "rejects every token when APPLE_CLIENT_IDS is empty" do
    ENV["APPLE_CLIENT_IDS"] = ""
    assert_raises(Identity::InvalidToken) { verify(token) }
  end

  test "rejects a token from another issuer" do
    assert_raises(Identity::InvalidToken) { verify(token("iss" => "https://evil.example")) }
  end

  test "rejects a token signed by a different key" do
    assert_raises(Identity::InvalidToken) { verify(token({}, OpenSSL::PKey::RSA.generate(2048))) }
  end

  test "rejects an expired token" do
    assert_raises(Identity::InvalidToken) { verify(token("exp" => 1.minute.ago.to_i)) }
  end

  test "rejects an unsigned token" do
    unsigned = JWT.encode({ "iss" => "https://appleid.apple.com", "aud" => CLIENT_ID, "sub" => "a-123" }, nil, "none", { kid: "a1" })
    assert_raises(Identity::InvalidToken) { verify(unsigned) }
  end

  test "rejects an unverified email" do
    assert_raises(Identity::InvalidToken) { verify(token("email_verified" => "false")) }
  end

  test "refetches the key set once when the key id is unknown (Apple rotated keys)" do
    calls = []
    jwks = ->(force: false) { calls << force; force ? @jwks : { "keys" => [] } }
    result = Identity::AppleToken.stub(:jwks, jwks) { Identity::AppleToken.verify(token) }
    assert_equal "a-123", result[:uid]
    assert_equal [ false, true ], calls
  end
end
