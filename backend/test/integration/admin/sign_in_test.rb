require "test_helper"
require_relative "admin_test_helper"

# Staff sign-in to the admin panel (spec, "Admin panel sign-in", Decided 7 and 8 Dec 2026): Google,
# HiCoach's own @hicoach.app Workspace accounts only, and only those on the staff list.
class AdminSignInTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  test "signed out, every admin page goes to the sign-in page, which is kept private" do
    get "/admin/chats"
    assert_redirected_to "/admin/sign_in"
    get "/admin/staff"
    assert_redirected_to "/admin/sign_in"

    get "/admin/sign_in"
    assert_response :ok
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_includes response.body, "@hicoach.app Google account"
  end

  test "someone on the staff list signs in with their HiCoach Google account and gets the admin role" do
    StaffMember.create!(email: "sam@hicoach.app")
    travel_to(t("2026-12-12 09:00")) { google_sign_in(staff_claims("sam@hicoach.app")) }

    assert_response :ok
    assert_equal true, response.parsed_body["ok"]
    user = User.find_by!(email: "sam@hicoach.app")
    assert user.has_role?("admin")
    staff = StaffMember.active.find_by!(email: "sam@hicoach.app")
    assert_equal user, staff.user
    assert_equal t("2026-12-12 09:00"), staff.last_signed_in_at

    get "/admin/chats"
    assert_response :ok
  end

  test "the email on the list matches whatever its case" do
    StaffMember.create!(email: "Sam@HiCoach.app")
    google_sign_in(staff_claims("sam@hicoach.app"))
    assert_response :ok
  end

  test "a personal Gmail account is refused" do
    google_sign_in(staff_claims("sam.staff@gmail.com", hd: nil))
    assert_response :unprocessable_entity
    assert_equal "Sign in with your @hicoach.app Google account.", response.parsed_body["error"]
    assert_nil User.find_by(email: "sam.staff@gmail.com")

    get "/admin/chats"
    assert_redirected_to "/admin/sign_in"
  end

  test "an account whose Workspace isn't HiCoach's is refused, whatever its email says" do
    StaffMember.create!(email: "sam@hicoach.app")
    google_sign_in(staff_claims("sam@hicoach.app", hd: "elsewhere.com"))
    assert_response :unprocessable_entity
    google_sign_in(staff_claims("sam@hicoach.app", hd: nil))
    assert_response :unprocessable_entity
  end

  test "a HiCoach account that isn't on the staff list is refused" do
    google_sign_in(staff_claims("new.hire@hicoach.app"))
    assert_response :unprocessable_entity
    assert_match "isn't on HiCoach's staff list", response.parsed_body["error"]
    assert_nil User.find_by(email: "new.hire@hicoach.app")
  end

  test "a token Google doesn't vouch for is refused" do
    Identity::GoogleToken.stub(:verify, ->(_) { raise Identity::InvalidToken }) do
      post "/admin/sign_in/google", params: { credential: "bad" }, as: :json
    end
    assert_response :unprocessable_entity
    assert_equal "That sign-in didn't work. Try again.", response.parsed_body["error"]
  end

  test "with Google's keys out of reach staff read that it's Google, not their sign-in" do
    Identity::GoogleToken.stub(:verify, ->(_) { raise Identity::ProviderUnavailable }) do
      post "/admin/sign_in/google", params: { credential: "good" }, as: :json
    end
    assert_equal "Google sign-in isn't available right now. Try again in a minute.", response.parsed_body["error"]
  end

  test "one home's IPv6 addresses count as one, and the home next door isn't held up" do
    store = ActiveSupport::Cache::MemoryStore.new
    try = ->(address) { post "/admin/sign_in/google", params: { credential: "bad" }, as: :json, env: { "REMOTE_ADDR" => address } }
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      Identity::GoogleToken.stub(:verify, ->(_) { raise Identity::InvalidToken }) do
        Admin::BaseController::REQUESTS_A_MINUTE.times { try.("2001:db8:1:1::#{(_1 + 1).to_s(16)}") }
        assert_response :unprocessable_entity
        try.("2001:db8:1:1::ffff")
        assert_response :too_many_requests
        try.("2001:db8:1:2::1")
        assert_response :unprocessable_entity
      end
    end
  end

  test "someone taken off the staff list is out at their next click" do
    sam = sign_in_staff("sam@hicoach.app")
    other = User.create!(email: "lee@hicoach.app", name: "Lee Staff", roles: %w[admin])
    Admin::StaffList.new(by: other).remove!(StaffMember.active.find_by!(user: sam))

    get "/admin/chats"
    assert_redirected_to "/admin/sign_in"
    assert_not sam.reload.has_role?("admin")
  end

  test "signing out ends the staff sign-in" do
    sign_in_staff
    delete "/admin/sign_in"
    assert_redirected_to "/admin/sign_in"
    get "/admin/chats"
    assert_redirected_to "/admin/sign_in"
  end

  test "signing in on the student pages doesn't sign anyone in to the admin panel" do
    post "/auth/password", params: { email: users(:daniel).email, password: "correct-horse", return_to: "/" }
    get "/admin/chats"
    assert_redirected_to "/admin/sign_in"
  end

  # The routes read ADMIN_HOST when the app starts, so the test loads them again with it set.
  test "with ADMIN_HOST set, the panel opens at the root of that host and nowhere else" do
    ENV["ADMIN_HOST"] = "admin.hicoach.app"
    Rails.application.reload_routes!

    host! "hicoach.app"
    get "/sign_in"
    assert_response :not_found
    get "/admin/sign_in"
    assert_response :not_found

    host! "admin.hicoach.app"
    get "/"
    assert_redirected_to "/sign_in"
    get "/sign_in"
    assert_response :ok
    assert_includes response.body, "\"/sign_in/google\""

    StaffMember.create!(email: "sam@hicoach.app")
    Identity::GoogleToken.stub(:verify, staff_claims("sam@hicoach.app")) do
      post "/sign_in/google", params: { credential: "token" }, as: :json
    end
    assert_response :ok
    get "/"
    assert_response :ok
    get "/chats", params: { view: "all" }
    assert_response :ok
    assert_includes response.body, "href=\"/staff\""
    # The student pages aren't on this host: anything that isn't the panel's goes to its start.
    [ "/admin/chats", "/home", "/daniel-reyes", "/nothing/here" ].each do |path|
      get path
      assert_redirected_to "http://admin.hicoach.app/", path
    end
    get "/up"
    assert_response :ok
  ensure
    ENV.delete("ADMIN_HOST")
    Rails.application.reload_routes!
  end

  test "with ADMIN_HOST set, a page asked of the API's host opens on hicoach.app, and the API stays" do
    ENV["ADMIN_HOST"] = "admin.hicoach.app"
    Rails.application.reload_routes!

    host! "api.hicoach.app"
    [ "/", "/home", "/daniel-reyes?length=90", "/sign_in", "/nothing/here" ].each do |path|
      get path
      assert_redirected_to "https://hicoach.app#{path}", path
    end
    get "/api/v1/app_version"
    assert_response :ok
    get "/api/v1/nothing"
    assert_response :not_found
    post "/webhooks/airwallex", params: "{}", headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :not_found # Airwallex's address itself, with no message secret here.
    assert_empty response.body
    get "/cable"
    assert_response :not_found
    get "/up"
    assert_response :ok
    JobsHealth.stub(:ok?, true) { get "/up/jobs" }
    assert_response :ok

    host! "hicoach.app"
    get "/home"
    assert_response :ok
  ensure
    ENV.delete("ADMIN_HOST")
    Rails.application.reload_routes!
  end
end
