require "test_helper"
require Rails.root.join("test/support/explore_world")

# The heart on hicoach.app (spec, "Find a coach, 14 Dec 2026"; slice 11, piece 7): on each Find a coach card and
# on a booking page, "Your favourites" at the top of /explore for the signed-in login, and the sign-in round trip
# for someone signed out. The fixture coaches have no rate, so only the coaches a test makes are listed.
class WebFavouritePagesTest < ActionDispatch::IntegrationTest
  include ExploreWorld

  setup { travel_to(t("2026-12-14 10:00")) }

  def lisa = users(:lisa)
  def sign_in_as(user, return_to: "/explore") = post("/auth/password", params: { email: user.email, password: "correct-horse", return_to: return_to })
  def favourites_names = css_select(".web-explore-favourites .web-explore-link").map(&:text)
  def heart_names = css_select("button.web-heart .web-sr").map(&:text)

  test "signed in, the heart adds the coach and comes back to the same page with its filters, at the card" do
    ada = make_coach("Ada Low", tags: %w[kid_friendly])
    sign_in_as(lisa)
    page = "/explore?sport=tennis&tags=kid_friendly&area=tampines"

    get page
    assert_select "#coach-ada-low form.web-heart-form[action='/ada-low/favourite'][method=post]" do
      assert_select "input[name=_method]", 0
      assert_select "input[name=return_to][value=?]", page
      assert_select "button.web-heart:not(.web-heart-on)[title=?]", "Add Ada Low to your favourites"
    end
    assert_select ".web-explore-favourites", 0, "none yet"

    2.times do
      post "/ada-low/favourite", params: { return_to: page }
      assert_redirected_to "#{page}#coach-ada-low"
    end
    assert_equal 1, Favourite.where(user: lisa, coach_profile: ada).count, "the same request twice keeps one"

    follow_redirect!
    assert_select "h2#explore-favourites", "Your favourites"
    assert_equal [ "Ada Low" ], favourites_names
    assert_equal [ "Remove Ada Low from your favourites" ] * 2, heart_names, "the heart in Your favourites and in the list"
    assert_select "#coach-ada-low form.web-heart-form input[name=_method][value=delete]"
    assert_select "#coach-ada-low button.web-heart.web-heart-on"
    assert_select "[id=coach-ada-low]", 1, "the id is on the page once"
  end

  test "signed in, removing twice is fine and the coach leaves Your favourites" do
    ada = make_coach("Ada Low")
    Favourites::Add.call(user: lisa, coach: ada)
    sign_in_as(lisa)

    2.times do
      delete "/ada-low/favourite", params: { return_to: "/explore" }
      assert_redirected_to "/explore#coach-ada-low"
    end
    assert_empty Favourite.all
    follow_redirect!
    assert_select ".web-explore-favourites", 0
    assert_equal [ "Add Ada Low to your favourites" ], heart_names
  end

  test "Your favourites shows only the signed-in login's own, and nothing signed out or with none" do
    ada = make_coach("Ada Low")
    make_coach("Ben Ong")
    Favourites::Add.call(user: users(:marcus), coach: ada)

    get "/explore"
    assert_select ".web-explore-favourites", 0, "signed out"
    assert_select "#explore-favourites", 0
    sign_in_as(lisa)
    get "/explore"
    assert_select ".web-explore-favourites", 0, "Lisa has none; Marcus's aren't hers"
    assert_equal [ "Add Ada Low to your favourites", "Add Ben Ong to your favourites" ], heart_names.sort

    Favourites::Add.call(user: lisa, coach: ada)
    get "/explore?area=tampines"
    assert_equal [ "Ada Low" ], favourites_names
  end

  test "Your favourites says how far each is from the area picked, keeps the filters, and is on the first page only" do
    Favourites::Add.call(user: lisa, coach: make_coach("Ada Low", rates: { "Padel" => 5000 }, place: :kallang))
    21.times { make_coach("Coach #{format('%02d', _1)}") }
    sign_in_as(lisa)

    get "/explore?sport=tennis&area=geylang"
    assert_equal [ "Ada Low" ], favourites_names, "whatever the sport picked"
    assert_select ".web-explore-favourites .web-explore-distance", "About 2 km from Geylang"
    assert_select ".web-explore-favourites form.web-heart-form input[name=return_to][value=?]", "/explore?sport=tennis&area=geylang"
    get "/explore?sport=tennis&area=geylang&page=2"
    assert_empty favourites_names
  end

  test "a favourite hidden for penalty points stays in Your favourites, and its booking page can still be booked" do
    ada = make_coach("Ada Low")
    Favourites::Add.call(user: lisa, coach: ada)
    give_points(ada, 5)
    sign_in_as(lisa)

    get "/explore"
    assert_equal [ "Ada Low" ], favourites_names
    assert_select "ul[data-more-coaches-target=list]", 0, "not in the list under it"
    assert_select ".web-explore-favourites a.web-explore-link[href=?]", "/ada-low?from=%2Fexplore"

    get "/ada-low"
    assert_response :ok
    assert_select "form.web-book-form[action='/ada-low/book']"
    assert_select "button.web-heart.web-heart-on .web-sr", "Remove Ada Low from your favourites"
  end

  test "a switched-off coach leaves Your favourites, can't be added, and can still be removed" do
    ada = make_coach("Ada Low")
    make_coach("Ben Ong")
    Favourites::Add.call(user: lisa, coach: ada)
    ada.user.update_columns(switched_off_at: Time.current)
    sign_in_as(lisa)

    get "/explore"
    assert_select ".web-explore-favourites", 0
    post "/ada-low/favourite", params: { return_to: "/explore" }
    assert_response :not_found
    get "/ada-low/favourite"
    assert_response :not_found
    delete "/ada-low/favourite", params: { return_to: "/explore" }
    assert_redirected_to "/explore#coach-ada-low"
    assert_empty Favourite.all
  end

  test "a coach who can't be booked or isn't there is not found" do
    make_coach("No Hours", hours: false)
    sign_in_as(lisa)
    post "/no-hours/favourite"
    assert_response :not_found
    post "/nobody-here/favourite"
    assert_response :not_found
    delete "/nobody-here/favourite"
    assert_response :not_found
    assert_empty Favourite.all
  end

  test "the booking page's heart: named, its state, and back to the page" do
    make_coach("Ada Low")
    get "/ada-low"
    assert_select "form.web-heart-form[action='/ada-low/favourite'][method=get] button.web-heart .web-sr", "Add Ada Low to your favourites"

    sign_in_as(lisa, return_to: "/ada-low")
    get "/ada-low?length=90"
    assert_select "form.web-heart-form[method=post] input[name=return_to][value='/ada-low?length=90']"
    post "/ada-low/favourite", params: { return_to: "/ada-low?length=90" }
    assert_redirected_to "/ada-low?length=90"
    follow_redirect!
    assert_select "header.web-book-head button.web-heart.web-heart-on[title=?]", "Remove Ada Low from your favourites"
    assert_select "button.web-heart .web-sr", "Remove Ada Low from your favourites"
    make_coach("Cara Lim")
    get "/cara-lim"
    assert_select "button.web-heart .web-sr", "Add Cara Lim to your favourites"
  end

  test "the coach's own page and card and a closed coach's page have no heart" do
    ada = make_coach("Ada Low")
    make_coach("No Hours", hours: false)
    make_coach("Bea Tan")
    ada.user.update!(password: "correct-horse", whatsapp_number: "+6591230099")
    sign_in_as(ada.user, return_to: "/ada-low")
    get "/ada-low"
    assert_select "h1.web-book-title", "Ada Low", "her own page"
    assert_select "button.web-heart", 0
    get "/explore"
    assert_select "#coach-ada-low", 1
    assert_select "#coach-ada-low button.web-heart", 0, "her own card"
    assert_select "#coach-bea-tan button.web-heart", 1
    get "/no-hours"
    assert_select ".web-box p", /isn't taking bookings here yet/
    assert_select "button.web-heart", 0
  end

  test "signed out, the heart goes to sign-in and comes back to the page, with nothing added on the way" do
    make_coach("Ada Low")
    page = "/explore?sport=tennis&area=tampines"
    get page
    assert_select "#coach-ada-low form.web-heart-form[action='/ada-low/favourite'][method=get]" do
      assert_select "input[name=return_to][value=?]", page
      assert_select "button.web-heart .web-sr", "Add Ada Low to your favourites"
    end

    get "/ada-low/favourite", params: { return_to: page }
    assert_response :ok
    assert_select "main h1", "Keep Ada in your favourites"
    assert_select "main .web-head-line", "Sign in and you come back to the page you were on. Then press the heart again."
    assert_select ".web-sign-in input[name=return_to][value=?]", page
    assert_select "a.web-keep[href=?]", page, "Not now"

    # The email form comes back to the page; Google and Apple reload this one, which then goes back.
    sign_in_as(lisa, return_to: page)
    assert_redirected_to page
    get "/ada-low/favourite", params: { return_to: page }
    assert_redirected_to page
    assert_empty Favourite.all
  end

  test "a heart sent signed out (a page from before signing out) opens the sign-in, and adds nothing" do
    make_coach("Ada Low")
    post "/ada-low/favourite", params: { return_to: "/explore?sport=tennis" }
    assert_redirected_to "/ada-low/favourite?#{{ return_to: '/explore?sport=tennis' }.to_query}"
    assert_empty Favourite.all
  end

  test "a return address off the site, or one that can't be read, goes back to the booking page" do
    make_coach("Ada Low")
    sign_in_as(lisa)
    [ "https://elsewhere.example", "//elsewhere.example", "//2130706433/explore", "/explore?x=<script>", "/explore#top" ].each do |back|
      post "/ada-low/favourite", params: { return_to: back }
      assert_redirected_to "/ada-low", back
    end
  end
end
