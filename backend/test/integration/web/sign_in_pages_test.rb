require "test_helper"
require "minitest/mock"

# The sign-in box on the student pages when things don't go straight: a page left open while its session
# ended, and a Google account whose email already has a HiCoach account with a password.
class WebSignInPagesTest < ActionDispatch::IntegrationTest
  LISA = "lisa.moh@example.sg".freeze

  setup { users(:lisa).update!(email: LISA, whatsapp_number: "+6591234567") }

  # Tests run with the forgery check off, and a browser doesn't.
  def with_forgery_check
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def google(claims = {}, **sent)
    Identity::GoogleToken.stub(:verify, { uid: "g-lisa", email: LISA, name: "Lisa", hd: nil }.merge(claims)) do
      post "/auth/google", params: { credential: "x", **sent }, as: :json
    end
  end

  def signed_in?
    get "/account"
    css_select(".web-page-sub").text == users(:lisa).name
  end

  test "the box says the app's terms sentence, with both pages as links" do
    get "/account"
    assert_equal "By continuing you agree to our terms and privacy policy.", css_select("#sign-in-terms").text.squish
    assert_equal({ "terms" => "https://hicoach.app/terms", "privacy policy" => "https://hicoach.app/privacy" },
                 css_select("#sign-in-terms a").to_h { [ _1.text, _1["href"] ] })
  end

  test "signing out has the browser drop the pages it kept, so Back on a shared computer shows none of them" do
    post "/auth/password", params: { email: LISA, password: "correct-horse", return_to: "/account" }
    assert_nil response.headers["Clear-Site-Data"]
    delete "/auth", params: { return_to: "/account" }
    assert_equal '"cache"', response.headers["Clear-Site-Data"]
    assert_not signed_in?

    # Signed out by HiCoach: the next page does it.
    post "/auth/password", params: { email: LISA, password: "correct-horse", return_to: "/account" }
    users(:lisa).update_columns(switched_off_at: Time.current)
    get "/account"
    assert_equal '"cache"', response.headers["Clear-Site-Data"]
  end

  test "a sign-in page left open too long comes back fresh, says so and keeps the email" do
    with_forgery_check do
      post "/auth/password", params: { email: LISA, password: "correct-horse", return_to: "/account" }
      assert_redirected_to "/account"
      follow_redirect!
    end
    assert_select "#sign-in-error:not([hidden])", "This page was open too long. Sign in again."
    assert_select "input[name=email][value='#{LISA}']"
    refute signed_in?
  end

  test "Google from a page left open too long loads it again, which says so" do
    with_forgery_check { google({ email: "new@gmail.com" }) }
    assert_equal({ "reload" => true }, response.parsed_body)
    get "/account"
    assert_select "#sign-in-error:not([hidden])", "This page was open too long. Sign in again."
    refute User.exists?(email: "new@gmail.com")
  end

  test "signed in meanwhile in another tab, the old tab's Sign in shows the page signed in" do
    post "/auth/password", params: { email: LISA, password: "correct-horse", return_to: "/account" }
    with_forgery_check do
      post "/auth/password", params: { email: LISA, password: "correct-horse", return_to: "/account" }
      assert_redirected_to "/account"
    end
    assert signed_in?
    assert_select "#sign-in-error", 0
  end

  # The number's page is shorter: the browser would open it where the sign-in button was, past its title.
  test "a Google sign-in says when a name or number is asked first, so the page opens at its top" do
    google(password: "correct-horse")
    assert_equal({ "ok" => true }, response.parsed_body)

    delete "/auth"
    users(:lisa).update!(whatsapp_number: nil)
    google
    assert_equal({ "ok" => true, "asks" => true }, response.parsed_body)
    get "/account"
    assert_select "h1", "Your WhatsApp number"
  end

  # Spec, "Linking Google sign-in to an existing account": not a Gmail address, so the password is asked once.
  test "Google for an account with a password asks for it once, then opens the account every time" do
    google
    assert_response :unprocessable_content
    assert_equal({ "error" => "This email already has a HiCoach account. Enter its password once to sign in with Google from now on.",
                   "password_for" => LISA }, response.parsed_body)
    refute signed_in?

    google(password: "wrong")
    assert_equal({ "error" => "Email or password is not right." }, response.parsed_body)
    refute signed_in?
    assert_nil users(:lisa).reload.google_uid

    google(password: "correct-horse")
    assert_equal({ "ok" => true }, response.parsed_body)
    assert signed_in?

    delete "/auth"
    google
    assert_equal({ "ok" => true }, response.parsed_body)
    assert signed_in?
  end
end
