require "test_helper"

# What every student page carries around its content (design audit 001, 9 Dec 2026): the links to the
# website's terms, privacy policy and support, and a Google sign-in button that fits its card on a phone.
class WebPageFrameTest < ActionDispatch::IntegrationTest
  def with_google
    before = ENV["GOOGLE_WEB_CLIENT_ID"]
    ENV["GOOGLE_WEB_CLIENT_ID"] = "sample-web-client.apps.googleusercontent.com"
    yield
  ensure
    ENV["GOOGLE_WEB_CLIENT_ID"] = before
  end

  test "every page links to the terms, the privacy policy and support on hicoach.app, in a new tab" do
    get "/home"
    assert_response :ok
    %w[terms privacy support].each do |page|
      assert_includes response.body, %(<a href="https://hicoach.app/#{page}" target="_blank" rel="noopener">)
    end
    assert_includes response.body, %(<nav class="web-foot-links" aria-label="Help and terms">)
  end

  test "the website's pages are on hicoach.app even when the student pages run somewhere else" do
    before = ENV["WEB_BASE_URL"]
    ENV["WEB_BASE_URL"] = "https://test-backend.example"
    assert_equal "https://hicoach.app/terms", WebAddress.site("terms")
    assert_equal "https://test-backend.example/l/K7QM4", WebAddress.url("l/K7QM4")
  ensure
    ENV["WEB_BASE_URL"] = before
  end

  test "the Google button's width is set to the room in the card before Google's script reads it" do
    with_google { get "/home" }
    assert_response :ok
    body = response.body
    assert_includes body, %(id="google-sign-in")
    fit = body.index(%(holder.setAttribute("data-width", Math.max(200, Math.min(320, room)))))
    google = body.index(%(<script src="https://accounts.google.com/gsi/client" async></script>))
    assert fit, "the script that fits the button is on the page"
    assert google, "Google's script is on the page"
    assert_operator fit, :<, google
  end

  test "without a Google client id there is no Google button and no script of Google's" do
    before = ENV["GOOGLE_WEB_CLIENT_ID"]
    ENV["GOOGLE_WEB_CLIENT_ID"] = nil
    get "/home"
    assert_response :ok
    assert_not_includes response.body, "google-sign-in"
    assert_not_includes response.body, "accounts.google.com"
  ensure
    ENV["GOOGLE_WEB_CLIENT_ID"] = before
  end

  test "a wrong password comes back with the reason first and the email filled in; Sign in is the main button" do
    get "/home"
    assert_select "header.web-head.web-welcome h1", "Your lessons"
    assert_select "form[action='/auth/password'] button.web-button:not(.web-button-secondary)", "Sign in"
    assert_select "form[action='/auth/password'] input[name=email][value=?]", ""

    post "/auth/password", params: { email: users(:lisa).email, password: "not-her-password", return_to: "/home" }
    assert_redirected_to "/home"
    follow_redirect!
    assert_select ".web-sign-in > h2 + p#sign-in-error[role=alert]:not([hidden])", "Email or password is not right."
    assert_select "details.web-email[open] form[action='/auth/password'] input[name=email][value=?]", users(:lisa).email
    assert_select "form[action='/auth/password'] input[name=password]:not([value])"
    assert_select "form[action='/auth/password'] input[name=return_to][value='/home']"
  end

  test "pages with nothing else to show carry their name in the band, not in a loose card" do
    paths = %w[/home /lessons /messages /account /auth/forgot /l/NOT-A-LINK]
    paths.each do |path|
      get path
      assert_select "header.web-head h1", { count: 1 }, path
      assert_select ".web-card", { count: 0 }, path
    end
  end

  test "the sign-in hint names only the buttons the page shows, and is gone with none" do
    before = ENV.values_at("GOOGLE_WEB_CLIENT_ID", "APPLE_WEB_CLIENT_ID")
    ENV["APPLE_WEB_CLIENT_ID"] = nil
    ENV["GOOGLE_WEB_CLIENT_ID"] = nil
    get "/home"
    assert_not_includes response.body, "New to HiCoach?"

    with_google { get "/home" }
    assert_includes response.body, "New to HiCoach? Continue with Google to make your account."

    ENV["APPLE_WEB_CLIENT_ID"] = "app.hicoach.web"
    with_google { get "/home" }
    assert_includes response.body, "New to HiCoach? Continue with Google or Apple to make your account."
  ensure
    ENV["GOOGLE_WEB_CLIENT_ID"], ENV["APPLE_WEB_CLIENT_ID"] = before
  end
end
