require "test_helper"

# Google's and Apple's keys, when they can't be read for a moment (Identity::ProviderKeys, GoogleKeys, AppleToken.jwks).
class Identity::ProviderKeysTest < ActiveSupport::TestCase
  CLIENT_ID = "test-client".freeze

  setup do
    @key = OpenSSL::PKey::RSA.new(2048)
    @old_ids = ENV.values_at("GOOGLE_CLIENT_IDS", "APPLE_CLIENT_IDS")
    ENV["GOOGLE_CLIENT_IDS"] = ENV["APPLE_CLIENT_IDS"] = CLIENT_ID
    @cache, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new
    @asked = 0
    @answer = keys("k1")
    Identity::GoogleKeys.instance_variable_set(:@current, nil)
    travel_to t("2026-12-14 07:00")
  end

  teardown do
    Rails.cache = @cache
    ENV["GOOGLE_CLIENT_IDS"], ENV["APPLE_CLIENT_IDS"] = @old_ids
    Identity::GoogleKeys.instance_variable_set(:@current, nil)
  end

  def keys(*ids) = { keys: ids.map { JWT::JWK.new(@key, kid: _1).export.merge(alg: "RS256", use: "sig") } }.to_json

  # Google or Apple answers @answer, or raises it.
  def with_provider(&)
    http = Object.new
    test = self
    http.define_singleton_method(:get) { |_path| test.answer }
    Net::HTTP.stub(:start, ->(*, **, &block) { block.call(http) }, &)
  end

  def answer
    @asked += 1
    raise @answer if @answer.is_a?(Class)

    Net::HTTPOK.new("1.1", "200", "OK").tap { |ok| body = @answer; ok.define_singleton_method(:body) { body } }
  end

  def token(iss, kid: "k1")
    JWT.encode({ iss: iss, aud: CLIENT_ID, sub: "s-1", email: "a@example.com", email_verified: true, exp: 1.day.from_now.to_i }, @key, "RS256", kid: kid)
  end

  def google = Identity::GoogleToken.verify(token("https://accounts.google.com"))[:uid]
  def apple(kid: "k1") = Identity::AppleToken.verify(token("https://appleid.apple.com", kid: kid))[:uid]

  test "Google sign-in works again seconds after its keys can be read, not an hour later" do
    with_provider do
      [ Errno::ECONNREFUSED, Net::ReadTimeout, SocketError ].each do |down|
        @answer = down
        assert_raises(Identity::ProviderUnavailable) { google }
        travel 11.seconds
      end
      @answer = keys("k1")
      assert_equal "s-1", google
      assert_equal "s-1", google
      assert_equal 4, @asked
    end
  end

  test "while they can't be read, people who sign in at the same moment don't each wait for it" do
    @answer = Net::ReadTimeout
    with_provider do
      3.times { assert_raises(Identity::ProviderUnavailable) { google } }
      3.times { assert_raises(Identity::ProviderUnavailable) { apple } }
    end
    assert_equal 2, @asked
  end

  test "a token none of Google's keys fits asks for new ones at most once a minute" do
    with_provider do
      google
      stranger = JWT.encode({ iss: "https://accounts.google.com", aud: CLIENT_ID, sub: "x" }, OpenSSL::PKey::RSA.new(2048), "RS256")
      3.times { assert_raises(Identity::InvalidToken) { Identity::GoogleToken.verify(stranger) } }
      assert_equal 1, @asked
      travel 61.seconds
      3.times { assert_raises(Identity::InvalidToken) { Identity::GoogleToken.verify(stranger) } }
      assert_equal 2, @asked
    end
  end

  test "a token with a key Apple never named doesn't lose the keys kept while Apple is down" do
    with_provider do
      assert_equal "s-1", apple
      @answer = Net::ReadTimeout
      assert_raises(Identity::ProviderUnavailable) { apple(kid: "made-up") }
      assert_equal "s-1", apple
    end
  end

  test "staff are told once when nobody has been able to sign in with it for 10 minutes" do
    @answer = Net::ReadTimeout
    with_provider do
      reports = capture_error_reports(Identity::ProviderUnavailable) do
        20.times do
          assert_raises(Identity::ProviderUnavailable) { google }
          travel 1.minute
        end
      end
      assert_equal 1, reports.size
      assert_includes reports.first.context[:what_it_means], "Google"
    end
  end
end
