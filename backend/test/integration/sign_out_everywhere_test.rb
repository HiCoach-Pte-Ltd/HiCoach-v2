require "test_helper"
require_relative "admin/admin_test_helper"

# "Sign out on all phones" (P37): in the app (DELETE /api/v1/sessions) and on hicoach.app/account/sign_out_everywhere.
class SignOutEverywhereTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  PATH = "/account/sign_out_everywhere".freeze
  NOTICE = "You are signed out on every phone and in every browser.".freeze

  setup { travel_to t("2026-12-12 08:45") }

  # A sign-in of the app, made the way every way in makes it: Mei Ling has only Google.
  def phone(user)
    token, payload = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil)
    user.on_jwt_dispatch(token, payload)
    bearer(token)
  end

  def opens?(headers)
    get "/api/v1/me", headers: headers
    response.successful?
  end

  def signed_in_here?
    get PATH
    response.successful?
  end

  test "somebody with only Google ends both phones, a browser and their notices, and signs in again afterwards" do
    mei = User.create!(name: "Mei Ling", email: "mei.ling@example.sg", roles: [ "student" ], google_uid: "g-9", whatsapp_number: "+6591230099")
    lost, here, lisas = phone(mei), phone(mei), phone(users(:lisa))
    PushDevice.create!(user: mei, allowlisted_jwt: mei.allowlisted_jwts.first, token: "lost-phone", platform: "ios",
                       allows_notifications: true, allows_alarm: false, app_version: "2.0.0", last_seen_at: Time.current)
    google = -> { Identity::GoogleToken.stub(:verify, { uid: "g-9", email: mei.email, name: mei.name }) { post "/auth/google", params: { credential: "x" } } }
    google.call
    assert signed_in_here?

    delete "/api/v1/sessions", headers: here
    assert_response :ok
    assert_equal({ "notice" => NOTICE }, response.parsed_body)

    assert_not opens?(lost)
    assert_not opens?(here)
    assert_not signed_in_here?, "the browser"
    assert_empty PushDevice.where(user: mei)
    assert opens?(lisas), "nobody else is signed out"
    travel 1.minute
    assert opens?(phone(mei))
    google.call
    assert signed_in_here?
  end

  test "on hicoach.app Account leads to a page that says what it does, and the button signs the phones out too" do
    sarah = users(:sarah_koh)
    sarah.update!(password: "correct-horse")
    lost = phone(sarah)
    get PATH
    assert_redirected_to "/account"
    post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: "/account" }
    get "/account"
    assert_select "a[href=?]", PATH, "Sign out on all phones"

    get PATH
    assert_select "h1", "Sign out on all phones"
    assert_select ".web-lines p", 2
    assert_select "a[href='/account']", "Stay signed in"
    assert opens?(lost), "reading the page ends nothing"

    post PATH
    assert_redirected_to "/home"
    follow_redirect!
    assert_select "[role=status]", NOTICE
    assert_not opens?(lost)
    assert_not signed_in_here?
  end

  test "a coach whose Apple Calendar goes off with it is told, once, as after a new password, and nobody else is" do
    daniel = users(:daniel)
    daniel.calendar_connections.destroy_all
    here = phone(daniel)
    PhoneCalendars.turn_on(daniel.allowlisted_jwts.first, phone_id: "daniels-iphone", replace: false)
    phone(users(:lisa)).then { delete "/api/v1/sessions", headers: _1 }
    assert_empty Notification.where(kind: "calendar_access_lost"), "no Apple Calendar, nothing to say"

    delete "/api/v1/sessions", headers: here
    assert_response :ok
    assert_empty CalendarConnection.where(user: daniel)
    told = Notification.where(kind: "calendar_access_lost").sole
    assert_equal [ daniel, true, true ], [ told.user, told.data["to_coach"], told.data["iphone"] ]
  end

  test "live chats are closed, and one that can't be stops nothing" do
    here = phone(users(:lisa))
    cut = []
    Chat::Live.stub(:cut, ->(user) { cut << user; raise "no connection" }) { delete "/api/v1/sessions", headers: here }
    assert_response :ok
    assert_equal [ users(:lisa) ], cut
    assert_not opens?(here)
  end

  test "the staff panel ends too for somebody on the staff" do
    sign_in_staff
    get "/admin"
    staff = User.find_by!(email: "sam@hicoach.app")
    assert_response :ok
    delete "/api/v1/sessions", headers: phone(staff)
    get "/admin"
    assert_redirected_to "/admin/sign_in"
  end
end
