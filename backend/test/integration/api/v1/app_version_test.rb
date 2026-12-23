require "test_helper"

# The app's "Update required" check (AppVersion): GET /api/v1/app_version, asked with no sign-in.
class AppVersionApiTest < ActionDispatch::IntegrationTest
  NOT_REQUIRED = { "update_required" => false }.freeze

  setup do
    oldest("ios", "2.1.0")
    oldest("android", "2.3.0")
  end

  # Staff's oldest version allowed on a platform, written straight to its row; nil takes it away.
  def oldest(platform, version)
    OldestAppVersion.where(platform: platform).delete_all
    OldestAppVersion.insert!({ platform: platform, version: version, changed_by_id: users(:daniel).id }) if version
  end

  def ask(**params)
    get "/api/v1/app_version", params: params
    assert_response :ok
    response.parsed_body
  end

  test "an iPhone app older than the oldest allowed is sent to the App Store, as the example says" do
    answer = ask(platform: "ios", version: "2.0.9")
    assert_matches_example "app_version.json", answer
    assert_equal JSON.parse(ExampleMatching::EXAMPLES_DIR.join("app_version.json").read), answer
    assert_equal Student::AppOffer::APP_STORE_URL, answer["store_url"]
  end

  test "an Android app older than its own oldest allowed is sent to Google Play" do
    assert_equal({ "update_required" => true, "title" => "Update HiCoach",
                   "line" => "This version of HiCoach is no longer supported. Update to keep using it.",
                   "button_label" => "Update on Google Play", "store_url" => Student::AppOffer::PLAY_URL },
                 ask(platform: "android", version: "2.2.0"))
  end

  test "each platform goes by its own oldest version" do
    assert_equal NOT_REQUIRED, ask(platform: "ios", version: "2.2.0")
    assert_equal true, ask(platform: "android", version: "2.2.0")["update_required"]
  end

  test "the oldest allowed version itself and anything newer need no update" do
    [ "2.1.0", "2.1", "2.1.1", "2.10.0", "3.0.0" ].each do |version|
      assert_equal NOT_REQUIRED, ask(platform: "ios", version: version), version
    end
  end

  test "versions are compared as numbers, part by part" do
    oldest("ios", "2.10.0")
    assert_equal true, ask(platform: "ios", version: "2.9.0")["update_required"]
    assert_equal NOT_REQUIRED, ask(platform: "ios", version: "2.10.0")
  end

  test "the build number the app writes after the name isn't compared" do
    assert_equal true, ask(platform: "ios", version: "1.4.0 (57)")["update_required"]
    assert_equal NOT_REQUIRED, ask(platform: "ios", version: "2.1.0 (1)")
    assert_equal NOT_REQUIRED, ask(platform: "ios", version: "2.2.0 (999)")
  end

  test "with no oldest version set, or a blank one, no update is ever required" do
    [ nil, "", "  " ].each do |unset|
      oldest("ios", unset)
      assert_equal NOT_REQUIRED, ask(platform: "ios", version: "0.0.1"), unset.inspect
    end
    assert_equal true, ask(platform: "android", version: "0.0.1")["update_required"], "Android keeps its own"
  end

  test "an oldest version that can't be read requires no update" do
    oldest("ios", "2.1.O")
    assert_equal NOT_REQUIRED, ask(platform: "ios", version: "0.0.1")
  end

  test "a version that can't be read requires no update" do
    [ "unknown", "", " ", "v1.4.0", "1.4.0-beta", "1.a.0", "(57)", "1..4" ].each do |version|
      assert_equal NOT_REQUIRED, ask(platform: "ios", version: version), version.inspect
    end
    assert_equal NOT_REQUIRED, ask(platform: "ios")
    get "/api/v1/app_version?platform=ios&version[]=1.0.0"
    assert_equal NOT_REQUIRED, response.parsed_body
    get "/api/v1/app_version?platform=ios&version[name]=1.0.0"
    assert_equal NOT_REQUIRED, response.parsed_body
  end

  test "a missing or unknown platform, and the browser build, require no update" do
    [ "web", "windows", "IOS", "" ].each do |platform|
      assert_equal NOT_REQUIRED, ask(platform: platform, version: "0.0.1"), platform.inspect
    end
    assert_equal NOT_REQUIRED, ask(version: "0.0.1")
    get "/api/v1/app_version?platform[]=ios&version=0.0.1"
    assert_equal NOT_REQUIRED, response.parsed_body
  end

  test "a signed-in app gets the same answer" do
    get "/api/v1/app_version", params: { platform: "ios", version: "2.0.0" }, headers: auth(:daniel)
    assert_response :ok
    assert_equal true, response.parsed_body["update_required"]
  end

  def notice(platform, words, to_version = nil)
    AppVersion.write_notice(platform: platform, words: words, to_version: to_version, by: users(:daniel))
  end

  test "the line on top comes with the answer, for its own kind of phone and version" do
    notice("ios", "Chat isn't working. Update HiCoach.", "2.1.0")
    line = { "update_required" => false, "notice" => "Chat isn't working. Update HiCoach." }
    assert_equal line, ask(platform: "ios", version: "2.1.0 (41)")
    assert_equal NOT_REQUIRED, ask(platform: "ios", version: "2.1.1")
    assert_equal NOT_REQUIRED, ask(platform: "ios", version: "unknown")
    assert_equal NOT_REQUIRED, ask(platform: "android", version: "2.3.0")
    # An app that must update shows that and nothing else.
    assert_not ask(platform: "ios", version: "2.0.0").key?("notice")

    notice("ios", "HiCoach is slow today.")
    assert_equal "HiCoach is slow today.", ask(platform: "ios", version: "9.0")["notice"]
    assert_equal "HiCoach is slow today.", ask(platform: "ios", version: "unknown")["notice"]
  end
end
