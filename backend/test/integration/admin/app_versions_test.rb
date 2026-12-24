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
    assert_includes response.body, "2.1.0, set by Sam Staff on"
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

  # The hidden "seen" of the forms on the page as it is now.
  def forms
    get "/admin/app_versions"
    css_select("section:has(#versions-ios) form").to_h { |f| [ f.at("input[name=_method]")["value"], f.at("input[name=seen]")["value"] ] }
  end

  test "an older page never overwrites a colleague's line or version unseen, and says who changed it and when" do
    travel_to Time.utc(2026, 12, 23, 7, 5)
    phone(users(:lisa), "ios", "2.2.0 (50)")
    empty = forms
    put "/admin/app_versions/ios/notice", params: { words: "Chat is down.", seen: empty["put"] }
    assert_equal "Chat is down.", AppNotice.sole.words
    older = forms

    sign_in_staff("ana@hicoach.app", name: "Ana Ong")
    travel 1.minute
    put "/admin/app_versions/ios/notice", params: { words: "Payments are down.", seen: older["put"] }
    set("ios", "2.1.0")
    travel 1.minute

    sign_in_staff
    who = "Nothing was done: Ana Ong changed this on Wed 23 Dec 2026, 3:06 pm, after you opened it. "
    delete "/admin/app_versions/ios/notice", params: { seen: older["delete"] }
    assert_equal "#{who}The line up now: Payments are down.", flash[:alert]
    put "/admin/app_versions/ios/notice", params: { words: "All works.", seen: older["put"] }
    assert_equal "#{who}The line up now: Payments are down.", flash[:alert]
    patch "/admin/app_versions/ios", params: { version: "2.0.0", seen: older["patch"] }
    assert_equal "#{who}The oldest version allowed is now 2.1.0.", flash[:alert]
    assert_equal [ "Payments are down.", "2.1.0" ], [ AppNotice.sole.words, OldestAppVersion.sole.version ]

    # With the page as it is now, each goes through. Taken down since, a line isn't put up in its place unseen either.
    now = forms
    patch "/admin/app_versions/ios", params: { version: "2.0.0", seen: now["patch"] }
    delete "/admin/app_versions/ios/notice", params: { seen: now["delete"] }
    assert_equal [ "2.0.0", 0 ], [ OldestAppVersion.sole.version, AppNotice.count ]
    put "/admin/app_versions/ios/notice", params: { words: "All works.", seen: now["put"] }
    assert_equal "Nothing was done: Sam Staff changed this on Wed 23 Dec 2026, 3:07 pm, after you opened it. No line is up now.", flash[:alert]
  end
end
