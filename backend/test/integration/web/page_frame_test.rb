require "test_helper"

# What every student page carries around its content (design audit 001, 9 Dec 2026): the links to the
# website's terms, privacy policy and support, and the sign-in box.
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
    # The coaches' line ("Coach more. Chase less.") isn't for students and parents (Joshua, 23 Dec 2026).
    assert_equal "HiCoach", css_select(".web-foot p").text
  end

  test "the website's pages are on hicoach.app even when the student pages run somewhere else" do
    before = ENV["WEB_BASE_URL"]
    ENV["WEB_BASE_URL"] = "https://test-backend.example"
    assert_equal "https://hicoach.app/terms", WebAddress.site("terms")
    assert_equal "https://test-backend.example/l/K7QM4", WebAddress.url("l/K7QM4")
  ensure
    ENV["WEB_BASE_URL"] = before
  end

  test "every page has the script that sends a form once, says so on its button and undoes it on the way back" do
    get "/home"
    assert_select "#web-sending[role=status]", 1
    assert_select "script", text: /addEventListener\("submit".*if \(sent\) \{ event\.preventDefault\(\); return; \}.*One moment.*addEventListener\("pageshow"/m
  end

  # The script turns the sheet on where a phone enlarges the text itself, so it has to find it.
  test "every page has the sheet for large text, for narrow screens only, and the script that measures the text" do
    get "/home"
    assert_select "head link#web-large-text[rel=stylesheet][media=?]", "(max-width: 17em)", 1
    assert_select "script", text: /getElementById\("web-large-text"\)/, count: 1
  end

  # The script gives the focus to the answer, for a screen reader that starts a new page at its top.
  def takes_focus_to_the_answer? = css_select("body > script").any? { _1.text.include?("shown.focus()") }

  test "a page that answers what was sent moves the focus to the answer, and an ordinary visit leaves it at the top" do
    get "/home"
    refute takes_focus_to_the_answer?

    post "/auth/password", params: { email: users(:lisa).email, password: "not-it", return_to: "/home" }
    follow_redirect!
    assert_select "#sign-in-error[role=alert]:not([hidden])"
    assert takes_focus_to_the_answer?

    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    get "/account"
    refute takes_focus_to_the_answer?
  end

  test "every page opens its pop-ups itself on a phone without the popover attribute, before the page's own scripts" do
    get "/home"
    assert_select "head script", text: /if \("popover" in HTMLElement\.prototype\) return;.*web-no-popover/m
  end

  test "a page with two sign-out buttons names each part of the page once" do
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    get "/account"
    assert_select "form[action='/auth']", minimum: 2
    ids = css_select("[id]").map { _1["id"] }
    assert_equal ids.uniq, ids
  end

  test "the sign-in pop-up opens from its link, so Shift+Tab goes back to the link and not to the page behind" do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    get "/daniel-reyes"
    assert_select "#sign-in[popover][role=dialog][autofocus]", 1
    assert_select "script", text: /showPopover\(\{ source: link \}\)/
  end

  test "Google's own button lies over ours: screen readers get Google's, and it goes if Google's script can't load" do
    with_google { get "/home" }
    assert_response :ok
    assert_select "#google-sign-in" do
      assert_select ".web-google-face[aria-hidden=true]", "Continue with Google"
      assert_select ".g_id_signin[data-text=continue_with][data-size=large]", 1
    end
    assert_select "script[src='https://accounts.google.com/gsi/client'][data-loads=google-sign-in]", 1
  end

  test "the page doesn't wait for Apple's script: pressed too early the button says so, and it goes if the script can't load" do
    before = ENV["APPLE_WEB_CLIENT_ID"]
    ENV["APPLE_WEB_CLIENT_ID"] = "app.hicoach.web"
    get "/home"
    assert_select "script[src^='https://appleid.cdn-apple.com/'][async][data-loads=apple-sign-in]", 1
    assert_select "#apple-sign-in + script[src^='https://appleid.cdn-apple.com/']", 1
    assert_includes response.body, "Apple's sign-in is still loading. Try again in a moment."
  ensure
    ENV["APPLE_WEB_CLIENT_ID"] = before
  end

  test "without JavaScript the sign-in box says what Google and Apple need, and nothing about them when they aren't set up" do
    with_google { get "/home" }
    assert_select ".web-sign-in noscript", text: /signing in with Google\? Turn on JavaScript in your browser\./
    get "/home"
    assert_select ".web-sign-in noscript", 0
  end

  test "\"or\" stands between the buttons and the email row, and is gone when email is the only way in" do
    with_google { get "/home" }
    assert_select ".web-sign-in > .web-or + details.web-email:not([open])", 1

    before = ENV.values_at("GOOGLE_WEB_CLIENT_ID", "APPLE_WEB_CLIENT_ID")
    ENV["GOOGLE_WEB_CLIENT_ID"] = ENV["APPLE_WEB_CLIENT_ID"] = nil
    get "/home"
    assert_select ".web-or", 0
    assert_select ".web-sign-in > details.web-email[open]", 1
  ensure
    ENV["GOOGLE_WEB_CLIENT_ID"], ENV["APPLE_WEB_CLIENT_ID"] = before if before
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

    # For 8 weeks after the move, somebody from the old app is told to come in the way they did there.
    V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, skip_reason: "deleted", created_at: 55.days.ago)
    with_google { get "/home" }
    assert_select "#sign-in-new", "New here? Start with Google or Apple. Had the old HiCoach app? Sign in the same way as before."
  ensure
    ENV["GOOGLE_WEB_CLIENT_ID"], ENV["APPLE_WEB_CLIENT_ID"] = before
  end
end
