require "test_helper"

# The cookie that keeps somebody signed in on hicoach.app: an answer that changes nothing in it leaves it alone
# (Web::BaseController#leave_unchanged_session). What must still work then.
class WebSessionCookieTest < ActionDispatch::IntegrationTest
  NAME = "_hicoach_session"
  PAGE = "/daniel-reyes"

  def written = Array(response.headers["Set-Cookie"]).flat_map(&:lines).grep(/\A#{NAME}=/)

  def sign_in
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: PAGE,
                                     authenticity_token: (css_select("meta[name=csrf-token]").first&.[]("content") if response) }.compact
    assert_redirected_to PAGE
  end

  # Tests run with the forgery check off, and a browser doesn't.
  def with_forgery_check
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def token = css_select("meta[name=csrf-token]").first["content"]

  test "somebody who only reads pages stays signed in: the cookie has no end that an answer would have to move" do
    travel_to t("2026-12-12 08:45")
    sign_in
    assert_no_match(/expires|max-age/i, written.sole)

    30.times do
      travel 4.days
      get PAGE
      assert_empty written
      assert_select "a", text: "Account"
    end
  end

  test "a page's form sends: on a first visit, from a page that left the cookie alone, and after signing in again" do
    with_forgery_check do
      get PAGE
      assert_equal 1, written.size, "the first page's form token"
      sign_in

      2.times do
        2.times { get PAGE }
        assert_empty written
        delete "/auth", params: { authenticity_token: token }
        assert_response :redirect
        get PAGE
        assert_select "a", text: "Account", count: 0
        sign_in
      end
    end
  end

  # As after a new secret, for which Rails is told the old one (cookies_rotations).
  test "a cookie written with an old secret is read, and written anew with today's" do
    app = Rails.application
    old = app.key_generator.generate_key("the old one", 32)
    rotations = app.env_config.fetch("action_dispatch.cookies_rotations").encrypted
    rotations << [ old ]
    lisa = users(:lisa)
    session = { session_id: SecureRandom.hex(16), user_id: lisa.id, password_stamp: lisa.authenticatable_salt, access_stamp: Identity::Access.stamp(lisa) }
    box = ActiveSupport::MessageEncryptor.new(old, cipher: "aes-256-gcm", serializer: ActiveSupport::MessageEncryptor::NullSerializer)
    cookies[NAME] = box.encrypt_and_sign(session.to_json, purpose: "cookie.#{NAME}")

    get PAGE
    assert_select "a", text: "Account"
    assert_equal 1, written.size, "the old cookie stayed"

    rotations.delete([ old ])
    get PAGE
    assert_select "a", text: "Account"
    assert_empty written
  ensure
    rotations&.delete([ old ])
  end
end
