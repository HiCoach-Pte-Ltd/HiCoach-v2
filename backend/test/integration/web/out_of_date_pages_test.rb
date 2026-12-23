require "test_helper"

# A page left open while the person signed in or out in another tab: its forms carry the token of the old
# session, which is refused. The page opens again and says so, in place of a reason that isn't the real one.
# Signing in from such a page is in sign_in_pages_test.
class WebOutOfDatePagesTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze
  CHECK = "This page was out of date, so nothing was sent. Check it, then send it again.".freeze

  setup { CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000) }

  def lisa = users(:lisa)
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def sign_in(user = lisa) = post("/auth/password", params: { email: user.email, password: "correct-horse" })

  # Sends as a page of another session does: with a token that no longer counts.
  def out_of_date
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  # What was picked and typed is put back by the browser, for the same account only (web/shared/_keep_script): the
  # server can't tell whose it was, so its page never holds it.
  test "a booking goes back to its page, nothing is booked, and what was typed isn't shown to whoever is signed in now" do
    at_sample_time do
      sign_in
      assert_no_difference -> { Lesson.count } do
        out_of_date do
          post "#{PAGE}/book", params: { sent_from: "#{PAGE}?length=60", times: [ "2026-12-13T09:00:00+08:00" ],
                                         learner_id: "new", child_name: "Benjamin", note: "Backhand please" }
        end
      end
      assert_response :see_other
      assert_redirected_to "#{PAGE}?length=60"
      follow_redirect!
      assert_select ".web-out-of-date[role=alert]", CHECK
      assert_select "form[data-keep='#{lisa.id}']", 1
      assert_not_includes response.body, "Benjamin"
      assert_not_includes response.body, "Backhand please"

      get PAGE
      assert_select ".web-out-of-date", 0
    end
  end

  test "signed out meanwhile, the page asks to sign in first" do
    out_of_date { post "#{PAGE}/favourite", params: { sent_from: PAGE } }
    assert_redirected_to PAGE
    follow_redirect!
    assert_select ".web-out-of-date", "This page was out of date, so nothing was sent. Sign in, then send it again."
  end

  test "a page's own script is told to open the page again, as the card form's does" do
    sign_in
    with_payments do
      out_of_date { post "/account/card/setup", headers: { "X-Reopens" => "1" }, as: :json }
      assert_response :unprocessable_entity
      assert_equal true, response.parsed_body["reload"]
      get "/account/card"
      assert_select ".web-out-of-date", CHECK

      # What a page asks for by itself is refused without a word on the next page.
      out_of_date { post "/account/places", params: { query: "Kallang" }, as: :json }
      assert_response :unprocessable_entity
      get "/account"
      assert_select ".web-out-of-date", 0
    end
  end

  test "it never leads off the site" do
    sign_in
    [ "https://elsewhere.example/", "//elsewhere.example" ].each do |elsewhere|
      out_of_date { post "#{PAGE}/favourite", params: { sent_from: elsewhere, return_to: PAGE } }
      assert_redirected_to PAGE
    end
  end

  # Not all of the form, as on the pages below: what else it showed may have changed since.
  test "what is written in a large box is kept in the tab on the other pages" do
    lesson = "/home/lessons/#{lessons(:chloe_today).id}"
    pages = [ "/chat/daniel-reyes", "#{PAGE}/report", "#{lesson}/cancel?scope=this_lesson" ]
    at_sample_time do
      sign_in
      pages.each do |page|
        get page
        assert_response :ok, page
        assert_select "form[data-keep-text='#{lisa.id}'] textarea", 1, page
        assert_select "script", { text: /form\[data-keep-text\]/, count: 1 }, page
      end
    end
  end

  # The keeping itself is the browser's (web/shared/_keep_script): each form a person books, joins or buys with is
  # marked for it, and the page has the script signed out too, where the sign-in that ran out is said.
  test "what is picked and typed is kept in the tab on every page that books, joins or buys" do
    coach = coach_profiles(:daniel)
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 70_000)
    link = PackageLink.create!(coach_profile: coach, package: package, payer: lisa, learner: learners(:chloe))
    params = ActionController::Parameters.new(student: { new: true, for_child: true }, starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60,
                                              repeats: false, place_chosen_by: "coach", location_name: "Condo court", court_booker: "student")
    lesson = LessonLinks::Create.new(coach, params, now: t("2026-12-12 08:45")).call
    at_sample_time do
      pages = [ PAGE, "/p/#{link.display_code}", "/l/#{lesson.display_code}" ]
      pages.each do |page|
        get page
        assert_select "form[data-keep]", 0, page
        assert_select "script", { text: /form\[data-keep\]/, count: 1 }, page
      end
      sign_in
      pages.each do |page|
        get page
        assert_select "form[data-keep='#{lisa.id}']", 1, page
        assert_select "script", { text: /form\[data-keep\]/, count: 1 }, page
      end
    end
  end
end
