require "test_helper"

# "Change password", in the app and on hicoach.app (Identity::ChangePassword): the current password first, every other
# sign-in ended, this one kept.
class ChangePasswordTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  NEW = "a-new-long-one".freeze

  def lisa = users(:lisa)
  def in_the_app(headers, current: "correct-horse", password: NEW)
    post "/api/v1/me/password", params: { current_password: current, password: password }, headers: headers, as: :json
    response.parsed_body.dig("error", "code")
  end
  def me(headers) = get("/api/v1/me", headers: headers).then { response.status }

  # A browser of its own, signed in to hicoach.app.
  def browser
    open_session.tap { _1.post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/account" } }
  end
  def signed_in?(page) = page.get("/account").then { page.response.body.include?("Sign out") }
  def on_the_web(page, current: "correct-horse", password: NEW)
    page.post "/account/password", params: { current_password: current, password: password }
    page.follow_redirect!
    page.response.body
  end

  test "in the app: this phone stays signed in, the others and hicoach.app don't, and an email says so" do
    here, other, page = auth(:lisa), auth(:lisa), browser
    assert signed_in?(page)
    perform_enqueued_jobs { assert_nil in_the_app(here) }
    assert_response :ok
    assert response.parsed_body.dig("user", "has_password")
    assert_equal [ 200, 401, false ], [ me(here), me(other), signed_in?(page) ]
    assert_nil Identity::PasswordLogin.call(email: lisa.email, password: "correct-horse")
    assert_equal lisa, Identity::PasswordLogin.call(email: lisa.email, password: NEW)

    mail = ActionMailer::Base.deliveries.last
    assert_equal "Your HiCoach password was changed", mail.subject
    [ mail.text_part, mail.html_part ].each do |part|
      assert_includes part.body.to_s, "by someone who typed the old one. Every other phone and browser has to sign in again."
    end
    assert_equal %w[password app], SecurityEvent.where(user: lisa, kind: "password_changed").sole.values_at(:way, :place)
  end

  test "a phone signed out by a new password says so; one she signed out herself, or signs in again, doesn't" do
    here, other, left = auth(:lisa), auth(:lisa), auth(:lisa)
    delete "/api/v1/session", headers: left
    assert_equal [ 401, "unauthorized" ], [ me(left), response.parsed_body.dig("error", "code") ]

    travel 2.days
    assert_nil in_the_app(here)
    # An app asks several things in the same moment, and each is refused with the reason.
    2.times do
      assert_equal 401, me(other)
      assert_equal({ "code" => "sign_in_ran_out", "message" => "Your password was changed, so you were signed out here. Sign in again " \
                                                               "with the new password." }, response.parsed_body["error"])
    end
    assert_equal 200, me(here)

    travel 1.minute
    post "/api/v1/sessions", params: { email: lisa.email, password: NEW }, as: :json
    again = bearer(response.parsed_body["token"])
    delete "/api/v1/session", headers: again
    assert_equal [ 401, "unauthorized" ], [ me(again), response.parsed_body.dig("error", "code") ]
  end

  # It stayed signed in when the others were signed out, so the new password isn't why it is out later.
  test "the phone the password was changed on doesn't read that the new password signed it out" do
    signed_out_on_all = lambda do |other|
      travel 1.day
      delete "/api/v1/sessions", headers: other
      assert_response :success
    end
    left_for_30_days = lambda do |other|
      travel 29.days
      assert_equal 200, me(other)
      travel 2.days
      AllowlistedJwt.sweep
      assert_equal 200, me(other)
    end
    [ [ signed_out_on_all, "correct-horse", NEW ], [ left_for_30_days, NEW, "another-long-one" ] ].each do |ended, current, password|
      travel 1.minute
      here = bearer(sign_in(:lisa, password: current))
      travel 1.minute
      assert_nil in_the_app(here, current: current, password: password)
      travel 1.minute
      ended.call(bearer(sign_in(:lisa, password: password)))
      assert_equal [ 401, "unauthorized" ], [ me(here), response.parsed_body.dig("error", "code") ]
    end
  end

  test "in the app: a wrong password, a short new one and a login without a password change nothing" do
    here, other = auth(:lisa), auth(:lisa)
    assert_no_changes -> { lisa.reload.encrypted_password } do
      assert_equal "wrong_password", in_the_app(here, current: "not-hers")
      assert_response :unprocessable_entity
      assert_equal "wrong_password", in_the_app(here, current: [ "correct-horse" ])
      assert_equal "invalid_password", in_the_app(here, password: "short")
    end
    lisa.update_columns(encrypted_password: nil)
    assert_equal "no_password", in_the_app(here, current: "")
    assert_equal false, (me(here) && response.parsed_body.dig("user", "has_password"))
    assert_equal [ 200, 200 ], [ me(here), me(other) ]
    assert_nil lisa.reload.encrypted_password

    in_the_app({})
    assert_response :unauthorized
  end

  test "on hicoach.app: this browser stays signed in, another and the app don't" do
    here, other, phone = browser, browser, auth(:lisa)
    here.get "/account"
    assert_includes here.response.body, %(href="/account/password")
    here.get "/account/password"
    assert_equal 200, here.response.status
    assert_includes on_the_web(here), "Password changed. Your other phones and browsers have to sign in again."
    assert_equal [ true, false, 401 ], [ signed_in?(here), signed_in?(other), me(phone) ]
    assert_equal lisa, Identity::PasswordLogin.call(email: lisa.email, password: NEW)
  end

  test "on hicoach.app: each refusal is under its own field, and what was typed isn't on the page" do
    here = browser
    page = Nokogiri::HTML5(on_the_web(here, current: "not-hers-1"))
    assert_equal "That isn't your current password.", page.at_css("#current_password-error").text.squish
    assert_not_includes page.to_s, "not-hers-1"
    page = Nokogiri::HTML5(on_the_web(here, password: "short"))
    assert_equal "Use a password of 8 characters or more.", page.at_css("#password-error").text.squish
    assert_nil page.at_css("#current_password-error")
  end

  test "on hicoach.app: with Google or Apple only there is no row and no page, and signed out it asks to sign in" do
    here = browser
    lisa.update_columns(encrypted_password: nil)
    page = open_session
    Identity::GoogleToken.stub(:verify, { uid: "g-lisa", email: lisa.email, name: "Lisa", hd: "example.sg" }) do
      page.post "/auth/google", params: { credential: "x" }, as: :json
    end
    page.get "/account"
    assert_includes page.response.body, "Sign out"
    assert_not_includes page.response.body, "/account/password"
    [ page, here, open_session ].each do |each|
      each.get "/account/password"
      assert_equal "/account", URI(each.response.location).path
    end
  end

  test "guesses at the current password count with those at signing in" do
    store = ActiveSupport::Cache::MemoryStore.new
    headers = auth(:lisa)
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      PasswordTryLimits::TRIES_AN_EMAIL.times { in_the_app(headers, current: "guess") }
      assert_equal "too_many_tries", in_the_app(headers)
      assert_response :too_many_requests
      post "/api/v1/sessions", params: { email: lisa.email, password: "correct-horse" }, as: :json
      assert_response :too_many_requests
    end
  end

  test "on hicoach.app: Forgot your current password? comes back to Account once the new one is set" do
    here = browser
    here.get "/account/password"
    here.assert_select "a[href=?]", "/auth/forgot?return_to=%2Faccount", text: "Forgot your current password?"
  end
end
