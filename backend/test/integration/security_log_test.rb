require "test_helper"
require "minitest/mock"
require_relative "admin/admin_test_helper"

# The security log (SecurityEvent; docs/data-retention.md): each way in writes one line, a try that fails writes none,
# and a person's admin page lists their last ones.
class SecurityLogTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include ActiveJob::TestHelper

  def daniel = users(:daniel)
  def log(user) = SecurityEvent.where(user: user).order(:created_at, :kind).pluck(:kind, :way, :place)
  def google(claims, &) = Identity::GoogleToken.stub(:verify, { name: "Daniel", hd: nil }.merge(claims), &)

  def emailed_code(purpose)
    perform_enqueued_jobs { yield }
    ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/] || flunk("no #{purpose} code was emailed")
  end

  test "the app: email and password, Google, and Apple; a wrong password isn't logged" do
    post "/api/v1/sessions", params: { email: daniel.email, password: "wrong" }, as: :json
    assert_response :unauthorized
    assert_empty log(daniel)

    post "/api/v1/sessions", params: { email: daniel.email, password: "correct-horse" }, as: :json
    google(uid: "g-new", email: "new@person.example") { post "/api/v1/sessions/google", params: { id_token: "x", adult: true }, as: :json }
    assert_response :created
    Identity::AppleToken.stub(:verify, { uid: "a-new", email: "other@person.example" }) do
      post "/api/v1/sessions/apple", params: { identity_token: "x", name: "Other", adult: true }, as: :json
    end
    assert_response :created

    assert_equal [ %w[sign_in password app] ], log(daniel)
    assert_equal [ %w[sign_in google app] ], log(User.find_by!(email: "new@person.example"))
    assert_equal [ %w[sign_in apple app] ], log(User.find_by!(email: "other@person.example"))
  end

  test "hicoach.app and the admin panel" do
    post "/auth/password", params: { email: daniel.email, password: "wrong" }
    post "/auth/password", params: { email: daniel.email, password: "correct-horse" }
    google(uid: "g-web", email: "web@person.example") { post "/auth/google", params: { credential: "x", adult: true }, as: :json }

    assert_equal [ %w[sign_in password web] ], log(daniel)
    assert_equal [ %w[sign_in google web] ], log(User.find_by!(email: "web@person.example"))
    assert_equal [ %w[sign_in google admin] ], log(sign_in_staff)
  end

  test "a new password after an emailed code: the change and the sign-in it brings, in the app and on hicoach.app" do
    code = emailed_code("reset") { post "/api/v1/password_resets", params: { email: daniel.email }, as: :json }
    post "/api/v1/password_resets/finish", params: { email: daniel.email, code: "00000000", password: "new-horse-battery" }, as: :json
    assert_empty log(daniel)
    post "/api/v1/password_resets/finish", params: { email: daniel.email, code: code, password: "new-horse-battery" }, as: :json
    assert_response :created
    assert_equal [ %w[password_changed password_reset app], %w[sign_in password_reset app] ], log(daniel)

    SecurityEvent.delete_all
    travel 2.minutes
    code = emailed_code("reset") { post "/auth/forgot", params: { email: daniel.email } }
    post "/auth/reset", params: { code: code, password: "another-horse-battery" }
    assert_equal [ %w[password_changed password_reset web], %w[sign_in password_reset web] ], log(daniel)
  end

  test "a moved account's Google sign-in is logged as Google once its emailed code is typed, not before" do
    tom = User.create!(email: "tom@oldclub.example", name: "Tom Lee", password: "from-v1-password", whatsapp_number: "+6591230010", v1_google_uid: "g-tom")
    google(uid: "g-tom", email: "tom.lee@newmail.example") { post "/auth/google", params: { credential: "x" }, as: :json }
    code = emailed_code("sign-in") { post "/auth/code", params: { return_to: "/home" } }
    assert_empty log(tom)
    post "/auth/confirm", params: { code: code, return_to: "/home" }
    assert_equal [ %w[sign_in google web] ], log(tom)
  end

  test "the person's admin page lists the last 10, newest first" do
    travel_to(t("2026-12-01 09:00")) { SecurityEvent.create!(user: daniel, kind: "password_changed", way: "password_reset", place: "web") }
    11.times { |i| travel_to(t("2026-12-12 08:00") + i.minutes) { SecurityEvent.signed_in(daniel, way: "apple", place: "app") } }
    sign_in_staff

    get "/admin/coaches/#{coach_profiles(:daniel).id}"
    rows = css_select("#sign-ins tbody tr").map { |row| row.css("td").map { _1.text.squish } }
    assert_equal 10, rows.size
    assert_equal [ "Sat 12 Dec 2026, 8:10 am", "Signed in", "Apple", "The app" ], rows.first

    get "/admin/students/#{users(:priya).id}"
    assert_select "#sign-ins", text: /No sign-in in the last year/
  end
end
