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

  # Spec, "Sign-in": the youngest age for your own sign-in is 18.
  test "someone new ticks that they are 18 or over before an account is made" do
    get "/account"
    assert_select "#sign-in-adult[hidden]" do
      assert_select "p", "Only people of 18 and over have their own sign-in."
      assert_select "label", "I'm 18 or over"
      assert_select "input[name=adult][required]:not([checked])"
      assert_select "p", "Under 18? A parent makes the account and adds you as their child."
    end

    someone = { uid: "g-new", email: "new@gmail.com", name: "Mei" }
    google(someone)
    assert_equal({ "adult_needed" => true }, response.parsed_body)
    google(someone, adult: false)
    assert_equal({ "adult_needed" => true }, response.parsed_body)
    refute User.exists?(email: "new@gmail.com")

    google(someone, adult: true)
    assert_equal({ "ok" => true, "asks" => true }, response.parsed_body, "their number is asked before the page they came for")
    assert User.exists?(email: "new@gmail.com")
  end

  test "a wrong password comes back to the open email row, below Google's button, with the email typed" do
    before = ENV["GOOGLE_WEB_CLIENT_ID"]
    ENV["GOOGLE_WEB_CLIENT_ID"] = "web-client"
    get "/account"
    assert_select ".web-sign-in details.web-email:not([open])", 1
    post "/auth/password", params: { email: LISA, password: "wrong", return_to: "/account" }
    follow_redirect!
    assert_select "#sign-in-error", "Email or password is not right."
    assert_select ".web-sign-in details.web-email[open] input[name=email][value=?]", LISA
  ensure
    ENV["GOOGLE_WEB_CLIENT_ID"] = before
  end

  test "a page opened signed out from a link is gone on to with all of its address" do
    page = "/home/lessons/#{lessons(:chloe_dec_19).id}/cancel?scope=this_and_following"
    get page
    follow_redirect!
    assert_select ".web-sign-in form[action='/auth/password'] input[name=return_to][value=?]", page
  end
end
