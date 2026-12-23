require "test_helper"
require_relative "admin_test_helper"

# The oldest app version allowed, set by staff for iPhone and for Android (AppVersion; spec, "The app",
# "Update required").
class AdminAppVersionsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { @sam = sign_in_staff }

  # A phone signed in with this version of the app.
  def phone(user, platform, version)
    give_phone(user, platform: platform).update!(app_version: version)
  end

  def set(platform, version)
    patch "/admin/app_versions/#{platform}", params: { version: version }
    assert_redirected_to "/admin/app_versions"
  end

  def required?(platform, version)
    get "/api/v1/app_version", params: { platform: platform, version: version }
    response.parsed_body["update_required"]
  end

  test "staff raise the oldest iPhone version, and an older iPhone must update while Android is left alone" do
    phone(users(:lisa), "ios", "2.0.0 (41)")
    phone(users(:priya), "ios", "2.1.0 (50)")
    phone(users(:daniel), "android", "2.0.0 (41)")

    set("ios", " 2.1.0 ")
    assert_equal "iPhones need HiCoach 2.1.0 or newer.", flash[:notice]
    assert_equal true, required?("ios", "2.0.0 (41)")
    assert_equal false, required?("ios", "2.1.0 (50)")
    assert_equal false, required?("android", "2.0.0 (41)")

    get "/admin/app_versions"
    assert_response :ok
    assert_select "input[name=version][value='2.1.0']", count: 1
    assert_includes response.body, "Set by Sam Staff on"
    assert_select "section", text: /iPhones/ do
      assert_select "tbody tr", count: 2
      assert_select "tbody tr", text: /2\.0\.0\s+1\s+Must update/
      assert_select "tbody tr", text: /2\.1\.0\s+1\s+Yes/
    end
    assert_select "section", text: /Android phones/ do
      assert_select "p", text: "Every version is allowed."
    end
  end

  test "the Staff page keeps who changed the oldest version, and from what, also once every version is allowed again" do
    phone(users(:lisa), "ios", "2.1.0 (50)")
    [ "2.0.0", "2.0.0", "2.1.0", "9.0.0", "", "" ].each { set("ios", _1) }

    get "/admin/staff"
    kept = css_select("[aria-label='Also done by staff'] tbody tr").map { |row| row.css("td")[1, 2].map { _1.text.strip } }
    assert_equal [ [ "Sam Staff", "iPhones: oldest version allowed changed from 2.1.0 to none" ],
                   [ "Sam Staff", "iPhones: oldest version allowed changed from 2.0.0 to 2.1.0" ],
                   [ "Sam Staff", "iPhones: oldest version allowed changed from none to 2.0.0" ] ], kept
  end

  test "a version newer than every phone signed in is refused, because nobody could get past the screen" do
    phone(users(:lisa), "ios", "2.0.0 (41)")
    phone(users(:priya), "ios", "2.1.0 (50)")

    set("ios", "2.2.0")
    assert_equal "No phone has HiCoach 2.2.0 or newer yet, so all iPhones would be locked out. The newest in use is 2.1.0.", flash[:alert]
    set("android", "2.0.0")
    assert_equal "No Android phones are signed in to HiCoach yet, so there is no version to compare with.", flash[:alert]
    assert_equal 0, OldestAppVersion.count
  end

  test "a version that isn't numbers and dots is refused" do
    phone(users(:lisa), "ios", "2.0.0 (41)")
    [ "2.0.O", "v2", "2.0.0 (41)", "1..2", "9" * 41 ].each do |version|
      set("ios", version)
      assert_equal "Type the version as numbers and dots, for example 2.1.0.", flash[:alert], version
      assert_equal :version, flash[:refused]["field"], "the box the keyboard goes to"
    end
    assert_equal 0, OldestAppVersion.count
  end

  test "an empty version allows every version again" do
    phone(users(:lisa), "ios", "2.1.0")
    set("ios", "2.1.0")
    assert_equal true, required?("ios", "2.0.0")

    set("ios", "")
    assert_equal "iPhones on every version can use HiCoach.", flash[:notice]
    assert_equal false, required?("ios", "2.0.0")
  end

  test "a platform that isn't iPhone or Android is refused" do
    set("windows", "1.0.0")
    assert_equal "Pick iPhone or Android.", flash[:alert]
  end

  test "signed out, the page asks for a sign-in and nothing is changed" do
    phone(users(:lisa), "ios", "2.1.0")
    delete "/admin/sign_in"
    patch "/admin/app_versions/ios", params: { version: "2.1.0" }
    assert_redirected_to "/admin/sign_in"
    assert_equal 0, OldestAppVersion.count
  end

  test "staff put a line in the app, see who wrote it, and take it down" do
    words = "Chat isn't working on iPhones. <b>Use</b> hicoach.app."
    put "/admin/app_versions/ios/notice", params: { words: " #{words} ", to_version: "2.0.0" }
    assert_redirected_to "/admin/app_versions"
    get "/admin/app_versions"
    assert_select "section", text: /iPhones/ do
      assert_select ".admin-app-line", text: words
      assert_select "p", text: /Up for version 2\.0\.0 and older\.\s+Written by Sam Staff on/
      assert_select "button", text: "Take it down"
    end
    assert_select "button", text: "Take it down", count: 1

    # A new line takes the place of the old one.
    put "/admin/app_versions/ios/notice", params: { words: "Chat works again.", to_version: "" }
    assert_equal [ [ "ios", "Chat works again.", nil ] ], AppNotice.pluck(:platform, :words, :to_version)

    delete "/admin/app_versions/ios/notice"
    assert_equal 0, AppNotice.count
    delete "/admin/app_versions/ios/notice"
    assert_equal [ "Put a line in the app on iPhones up to 2.0.0: #{words}", "Put a line in the app on iPhones: Chat works again.",
                   "Took down the line in the app on iPhones: Chat works again." ], StaffAction.order(:created_at).pluck(:words)
  end

  test "a line that is empty or too long, or a version that isn't one, is refused and changes nothing" do
    { { words: "  " } => [ "Write the line first.", :words ],
      { words: "a" * 141 } => [ "Keep the line to 140 characters. It has 141.", :words ],
      { words: "Hello", to_version: "2.x" } => [ "Type the version as numbers and dots, for example 2.1.0.", :to_version ] }.each do |sent, (why, box)|
      put "/admin/app_versions/ios/notice", params: sent
      assert_equal [ why, box ], [ flash[:alert], flash[:refused]["field"] ]
    end
    put "/admin/app_versions/web/notice", params: { words: "Hello" }
    assert_equal "Pick iPhone or Android.", flash[:alert]
    assert_equal 0, AppNotice.count + StaffAction.count
  end
end
