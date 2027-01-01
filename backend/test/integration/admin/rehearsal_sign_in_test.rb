require "test_helper"
require_relative "admin_test_helper"

# The sign-in of the site with a copy of the old app's real data (RehearsalSite), and that no other site has it.
class RehearsalSignInTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  CODE = "0123456789abcdef".freeze
  SETTINGS = { "HICOACH_REHEARSAL_DATABASE" => ApplicationRecord.connection.current_database, "REHEARSAL_SIGN_IN_CODE" => CODE,
               "AIRWALLEX_LIVE" => nil, "HICOACH_STAGING" => nil }.freeze

  def rehearsal(**changes)
    settings = SETTINGS.merge(changes.transform_keys(&:to_s))
    before = ENV.to_h.slice(*settings.keys)
    settings.each { |name, value| ENV[name] = value }
    yield
  ensure
    settings.each_key { ENV[_1] = before[_1] }
  end

  def sign_in(code = CODE) = post("/admin/sign_in/rehearsal", params: { code: code })

  test "the code signs in to the panel, by the same staff login each time" do
    rehearsal do
      get "/?authuser=0"
      assert_redirected_to "/admin"
      get "/admin/sign_in"
      assert_select "h1", "Sign in to the old app's data copy"
      assert_select "input[name=code]"

      2.times { sign_in " #{CODE}\n" }
      assert_redirected_to "/admin"
      assert_equal 1, StaffMember.active.joins(:user).where(users: { name: RehearsalSite::STAFF }).count
      get "/admin/students"
      assert_response :ok
    end
  end

  test "an import that replaces the staff login's address leaves the one login" do
    rehearsal do
      user = RehearsalSite.staff
      user.update_columns(email: "user-1@rehearsal.invalid")
      user.reload
      StaffMember.find_by!(user: user).update_columns(email: "staff-1@rehearsal.invalid")
      assert_equal user, RehearsalSite.staff
    end
  end

  test "a wrong or empty code, or none, signs nobody in" do
    rehearsal do
      [ "0123456789abcdee", "", nil, [ CODE ] ].each do |wrong|
        sign_in wrong
        assert_redirected_to "/admin/sign_in"
        assert_match "That isn't the code.", flash[:alert]
      end
      get "/admin/students"
      assert_redirected_to "/admin/sign_in"
      assert_not User.exists?(name: RehearsalSite::STAFF)
    end
  end

  test "codes can't be tried without end" do
    store = ActiveSupport::Cache::MemoryStore.new
    rehearsal do
      ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
        Admin::BaseController::REQUESTS_A_MINUTE.times { sign_in "0000000000000000" }
        sign_in
        assert_equal "Too many tries. Wait a minute and try again.", flash[:alert]
        get "/admin/students"
        assert_redirected_to "/admin/sign_in"
      end
    end
  end

  test "no other site has it, whatever single setting it was given by mistake" do
    { "the code is missing" => { REHEARSAL_SIGN_IN_CODE: nil }, "the code is short" => { REHEARSAL_SIGN_IN_CODE: "short" },
      "it isn't told it is the rehearsal" => { HICOACH_REHEARSAL_DATABASE: nil }, "another database is named" => { HICOACH_REHEARSAL_DATABASE: "v2_rehearsal" },
      "payments are live" => { AIRWALLEX_LIVE: "1" }, "it is the test site" => { HICOACH_STAGING: "1" } }.each do |why, change|
      rehearsal(**change) do
        sign_in change[:REHEARSAL_SIGN_IN_CODE].to_s.presence || CODE
        assert_response :not_found, why
        get "/"
        assert_response :not_found, why
        get "/admin/sign_in"
        assert_select "input[name=code]", 0, why
        get "/admin/students"
        assert_redirected_to "/admin/sign_in", why
      end
    end
    # On a deployed site only the database of that very name will do.
    rehearsal do
      Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("production")) { assert_not RehearsalSite.on? }
    end
  end

  test "a student's own pages open beside the panel, and nothing says the student signed in" do
    rehearsal do
      sign_in
      users(:lisa).update_columns(whatsapp_number: nil) # as the import leaves everybody
      get "/admin/students/#{users(:lisa).id}"
      assert_select "form[action='/admin/students/#{users(:lisa).id}/open_as'][target=_blank] button", "See HiCoach as #{users(:lisa).name} (new tab)"

      assert_no_difference -> { SecurityEvent.where(user: users(:lisa)).count } do
        post "/admin/students/#{users(:lisa).id}/open_as"
      end
      assert_redirected_to "/home"
      get "/account"
      assert_response :ok
      assert_includes response.body, users(:lisa).name
      assert_select "input[name=whatsapp_number]", 0
      get "/admin/students"
      assert_response :ok
    end
  end

  test "a switched-off account stays shut" do
    rehearsal do
      sign_in
      users(:lisa).update_columns(switched_off_at: Time.current)
      post "/admin/students/#{users(:lisa).id}/open_as"
      assert_redirected_to "/admin/students/#{users(:lisa).id}"
      assert_nil session[:user_id]
    end
  end

  test "staff of any other site can't open anybody's pages" do
    sign_in_staff
    get "/admin/students/#{users(:lisa).id}"
    assert_select "form[action$=open_as]", 0
    post "/admin/students/#{users(:lisa).id}/open_as"
    assert_response :not_found
    assert_nil session[:user_id]
  end

  test "a coach's booking page opens on this site, not on hicoach.app" do
    rehearsal do
      sign_in
      coach = users(:daniel).coach_profile
      get "/admin/coaches/#{coach.id}"
      assert_select "a[href='/#{coach.slug}']", "Booking page"
    end
  end
end
