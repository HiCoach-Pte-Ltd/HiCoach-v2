require "test_helper"
require "minitest/mock"

class Identity::GoogleTokenTest < ActiveSupport::TestCase
  CLIENT_ID = "test-client.apps.googleusercontent.com".freeze

  setup do
    @key = OpenSSL::PKey::RSA.generate(2048)
    @old_ids = ENV["GOOGLE_CLIENT_IDS"]
    ENV["GOOGLE_CLIENT_IDS"] = "other.apps.googleusercontent.com, #{CLIENT_ID}"
    info = Google::Auth::IDTokens::KeyInfo.new(id: "k1", key: @key.public_key, algorithm: "RS256")
    @key_source = Google::Auth::IDTokens::StaticKeySource.new([ info ])
  end

  teardown { ENV["GOOGLE_CLIENT_IDS"] = @old_ids }

  def token(overrides = {}, signing_key = @key)
    claims = { "iss" => "https://accounts.google.com", "aud" => CLIENT_ID, "sub" => "g-123", "email" => "a@gmail.com",
               "email_verified" => true, "name" => "A Coach", "exp" => 1.hour.from_now.to_i, "iat" => Time.now.to_i }.merge(overrides)
    JWT.encode(claims, signing_key, "RS256", { kid: "k1" })
  end

  def verify(token)
    Google::Auth::IDTokens.stub(:oidc_key_source, @key_source) { Identity::GoogleToken.verify(token) }
  end

  test "accepts a token whose audience is one of GOOGLE_CLIENT_IDS" do
    assert_equal({ uid: "g-123", email: "a@gmail.com", name: "A Coach", hd: nil }, verify(token))
  end

  test "returns the Google Workspace domain (hd) when the token has one" do
    assert_equal "example.sg", verify(token("email" => "a@example.sg", "hd" => "example.sg"))[:hd]
  end

  test "an empty hd claim comes back as nil" do
    assert_nil verify(token("hd" => ""))[:hd]
  end

  test "rejects a token whose audience is not in GOOGLE_CLIENT_IDS" do
    assert_raises(Identity::InvalidToken) { verify(token("aud" => "someone-else.apps.googleusercontent.com")) }
  end

  test "rejects every token when GOOGLE_CLIENT_IDS is empty" do
    ENV["GOOGLE_CLIENT_IDS"] = ""
    assert_raises(Identity::InvalidToken) { verify(token) }
  end

  test "rejects a token signed by a different key" do
    assert_raises(Identity::InvalidToken) { verify(token({}, OpenSSL::PKey::RSA.generate(2048))) }
  end

  test "rejects an expired token" do
    assert_raises(Identity::InvalidToken) { verify(token("exp" => 1.minute.ago.to_i)) }
  end

  test "rejects a token from another issuer" do
    assert_raises(Identity::InvalidToken) { verify(token("iss" => "https://evil.example")) }
  end

  test "rejects a token whose email is not verified" do
    assert_raises(Identity::InvalidToken) { verify(token("email_verified" => false)) }
  end

  test "rejects garbage" do
    assert_raises(Identity::InvalidToken) { verify("not.a.jwt") }
  end
end
