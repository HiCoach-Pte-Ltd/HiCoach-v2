require "test_helper"

# A login moved from the old app without a name is asked for one at its first sign-in on hicoach.app,
# before the page and before the WhatsApp number (v1 findings, 9.14).
class WebYourNameTest < ActionDispatch::IntegrationTest
  setup do
    users(:lisa).update!(name: "lisa.moh", name_needed: true, whatsapp_number: nil)
    travel_to(t("2026-12-12 08:45"))
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
  end

  test "the name is asked first, then the WhatsApp number, then the page" do
    get "/home"
    assert_response :ok
    assert_select "h1", "Your name"
    assert_select "form[action='/account/name'] input[name=return_to][value='/home']"

    post "/account/name", params: { name: "  Lisa   Moh ", return_to: "/home" }
    assert_redirected_to "/home"
    assert_equal [ "Lisa Moh", false ], users(:lisa).reload.slice(:name, :name_needed).values

    get "/home"
    assert_select "h1", "Your WhatsApp number"
  end

  test "their coaches see the name typed, on the page and in the app; their child keeps hers" do
    own = Learner.create!(user: users(:lisa), name: "lisa.moh")
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: users(:lisa), learner: own, joined_on: Date.new(2026, 9, 1))
    student = -> { get "/api/v1/coach/students", headers: auth(:daniel); response.parsed_body.to_json }
    assert_includes student.call, "lisa.moh"

    post "/account/name", params: { name: "Lisa Moh", return_to: "/home" }
    said = student.call
    assert_includes said, "Lisa Moh"
    assert_not_includes said, "lisa.moh"
    assert_equal [ "Lisa Moh", "Chloe" ], [ own.reload.name, learners(:chloe).reload.name ]

    patch "/api/v1/me", params: { name: "Lisa M" }, headers: auth(:lisa), as: :json
    assert_equal "Lisa M", own.reload.name
  end

  test "invisible marks that turn text around are taken out of a name, on the page and in the app; Arabic stays" do
    post "/account/name", params: { name: "\u202EnaT\u2067 Lisa", return_to: "/home" }
    assert_equal "naT Lisa", users(:lisa).reload.name

    patch "/api/v1/me", params: { name: "\u2066دانيال\u202B Tan" }, headers: auth(:lisa), as: :json
    assert_response :ok
    assert_equal "دانيال Tan", users(:lisa).reload.name
  end

  test "an empty or too long name is refused with the reason, and the typed text stays" do
    [ "   ", "x" * (User::NAME_MAX + 1) ].each do |typed|
      post "/account/name", params: { name: typed, return_to: "/home" }
      assert_redirected_to "/home"
      follow_redirect!
      assert_select "h1", "Your name"
      assert_select "#your-name-error", text: User::NAME_ASK
      assert_select "#your-name[aria-invalid=true]"
    end
    assert users(:lisa).reload.name_needed
    assert_equal "lisa.moh", users(:lisa).name
  end

  test "a login with a name is never asked" do
    users(:lisa).update!(name_needed: false, whatsapp_number: "+6591234567")
    get "/home"
    assert_select "h1", { text: "Your name", count: 0 }
  end

  test "Account's Your name row changes the name later; a refusal keeps what was typed" do
    users(:lisa).update!(name: "Lisa Moh", name_needed: false, whatsapp_number: "+6591234567")
    get "/account"
    assert_select "a.web-row-link[href='/account/name'] .web-row-value", "Lisa Moh"
    get "/account/name"
    assert_select "input[name=name][value='Lisa Moh']"
    assert_no_match "name yet", response.body

    post "/account/name", params: { name: "x" * 81, change: "1" }
    assert_redirected_to "/account/name"
    follow_redirect!
    assert_select "#your-name-error", User::NAME_ASK
    assert_select "input[name=name][value='#{'x' * 80}']"

    post "/account/name", params: { name: "Lisa Mok", change: "1" }
    follow_redirect!
    assert_select ".web-notice", "Name saved."
    assert_select ".web-page-sub", "Lisa Mok"
  end

  test "signed out, the page to change the name goes to Account, which asks to sign in" do
    delete "/auth"
    get "/account/name"
    assert_redirected_to "/account"
  end

  test "asked on a page, the name and then the number go on to that page" do
    get "/account/children"
    # The page's own form, as a browser sends it.
    answer = lambda do |field, typed|
      form = css_select("main form.web-box").sole
      kept = form.css("input[name=return_to]").to_h { [ _1["name"], _1["value"] ] }
      post form["action"], params: { field => typed, **kept }
      follow_redirect!
    end
    assert_select "h1", "Your name"
    answer.("name", "Lisa Moh")
    assert_select "h1", "Your WhatsApp number"
    answer.("whatsapp_number", "9123 4567")
    assert_equal "/account/children", request.path
    assert_select "h1", "Your children"
  end
end
