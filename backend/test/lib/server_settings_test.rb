require "test_helper"

# What stops a server from starting (config.ru, bin/jobs).
class ServerSettingsTest < ActiveSupport::TestCase
  LIVE = (ServerSettings::EVERYWHERE + ServerSettings::LIVE).index_with("made-up")
    .merge("AIRWALLEX_LIVE" => "1", "ADMIN_HOST" => "admin.hicoach.app", "GOOGLE_CLIENT_IDS" => "web, phone", "GOOGLE_WEB_CLIENT_ID" => "web",
           "APPLE_CLIENT_IDS" => "com.app.hiCoach,made-up", "MEDIA_BUCKET" => "photos", "ID_BUCKET" => "ids").freeze
  STAGING = ServerSettings::EVERYWHERE.index_with("made-up").merge("HICOACH_STAGING" => "1").freeze

  test "a live server with every setting starts" do
    assert_empty ServerSettings.wrong(LIVE)
    assert_empty ServerSettings.wrong(LIVE.merge("WEB_BASE_URL" => "https://hicoach.app"))
  end

  test "a live server names every setting that is missing or empty" do
    assert_equal [ "Not set: ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY, SMTP_PASSWORD." ],
                 ServerSettings.wrong(LIVE.except("ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY").merge("SMTP_PASSWORD" => " "))
  end

  test "a live server says what can't be right" do
    { "AIRWALLEX_LIVE" => "0", "SOLID_QUEUE_IN_PUMA" => "1", "WEB_BASE_URL" => "hicoach.app", "ADMIN_HOST" => "https://admin.hicoach.app",
      "GOOGLE_WEB_CLIENT_ID" => "another", "APPLE_WEB_CLIENT_ID" => "another", "ID_BUCKET" => "photos" }.each do |name, value|
      said = ServerSettings.wrong(LIVE.merge(name => value))
      assert_equal 1, said.size, name
      assert_includes said.first, name
    end
  end

  test "the test site and the rehearsal need only the keys, and never charge real cards" do
    assert_empty ServerSettings.wrong(STAGING)
    assert_empty ServerSettings.wrong(STAGING.except("HICOACH_STAGING").merge("HICOACH_REHEARSAL_DATABASE" => "hicoach_rehearsal"))
    assert_match(/AIRWALLEX_LIVE/, ServerSettings.wrong(STAGING.merge("AIRWALLEX_LIVE" => "1")).sole)
    assert_match(/DEVISE_JWT_SECRET_KEY/, ServerSettings.wrong(STAGING.except("DEVISE_JWT_SECRET_KEY")).sole)
  end

  test "stopping says which settings, and never what one holds" do
    _, said = capture_io { assert_raises(SystemExit) { ServerSettings.check!(LIVE.merge("GOOGLE_WEB_CLIENT_ID" => "secret-value")) } }
    assert_match(/\AHiCoach didn't start: GOOGLE_WEB_CLIENT_ID isn't one of GOOGLE_CLIENT_IDS\./, said)
    assert_not_includes said, "secret-value"
  end
end
