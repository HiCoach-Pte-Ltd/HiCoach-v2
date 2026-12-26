require "test_helper"
require Rails.root.join("test/support/explore_world")
require Rails.root.join("test/support/review_world")

# Reporting a coach's profile or a review on hicoach.app (spec, "Reporting a review or a coach's profile"): the
# links on the coach's page and the all-reviews page, the form, and the sign-in first for someone signed out.
class WebReportPagesTest < ActionDispatch::IntegrationTest
  include ExploreWorld
  include ReviewWorld

  setup do
    travel_to(t("2026-12-14 10:00"))
    @ada = make_coach("Ada Low")
  end

  def lisa = users(:lisa)
  def sign_in_as(user, return_to: "/explore") = post("/auth/password", params: { email: user.email, password: "correct-horse", return_to: return_to })

  test "a coach's profile: the link, a reason that is needed, then back with the line; the page then says it was reported" do
    sign_in_as(lisa)
    get "/ada-low"
    assert_select "a.web-report-link[href='/ada-low/report']", "Report this coach"

    get "/ada-low/report"
    assert_select "h1", "Report Ada's profile"
    assert_select "form[action='/ada-low/report'] textarea[name=reason][required][maxlength='500']"
    assert_includes response.body, "Ada isn&#39;t told."

    post "/ada-low/report", params: { reason: "  " }
    assert_response :unprocessable_entity
    assert_select "[role=alert]", "Say what happened, in up to 500 characters."
    post "/ada-low/report", params: { reason: "a" * 501 }
    assert_response :unprocessable_entity
    assert_select "textarea", "a" * 501
    assert_equal 0, ProfileReport.count

    2.times { post "/ada-low/report", params: { reason: "Not their photo." } }
    assert_redirected_to "/ada-low"
    assert_equal [ [ @ada.id, lisa.id, "Not their photo.", nil ] ], ProfileReport.pluck(:coach_profile_id, :reporter_id, :reason, :dealt_with_at)

    follow_redirect!
    assert_select ".web-notice[role=status]", "Thanks. HiCoach will look at this profile."
    assert_select "a.web-report-link", 0
    assert_select ".web-hint", "You reported this coach. HiCoach will look at it."
  end

  test "a review: the link on each review but the person's own, on both pages, and back to the page it came from" do
    theirs = make_review(@ada, name: "Ana Lim", stars: 1, words: "Rude words.")
    Review.create!(coach_profile: @ada, author: lisa, stars: 5, words: "Great.")
    sign_in_as(lisa)

    [ "/ada-low", "/ada-low/reviews" ].each do |page|
      get page
      links = css_select(".web-review-item a.web-report-link")
      assert_equal [ "/ada-low/report?#{{ return_to: page, review: theirs.id }.to_query}" ], links.map { _1["href"] }
      assert_equal "Report the review by Ana L.", links.first.text
    end

    get "/ada-low/report", params: { review: theirs.id, return_to: "/ada-low/reviews" }
    assert_select "h1", "Report this review"
    assert_select ".web-review-words", "Rude words."
    assert_select "textarea[name=reason]:not([required])[maxlength='300']"

    post "/ada-low/report", params: { review: theirs.id, return_to: "/ada-low/reviews", reason: "" }
    assert_redirected_to "/ada-low/reviews"
    assert_equal [ [ theirs.id, lisa.id, nil ] ], ReviewReport.pluck(:review_id, :reporter_id, :reason)
    follow_redirect!
    assert_select ".web-notice[role=status]", "Thanks. HiCoach will look at this review."
    assert_select ".web-review-item .web-hint", "You reported this review. HiCoach will look at it."
    assert_select ".web-review-item a.web-report-link", 0
  end

  test "signed out: the links are there, the page asks for a sign-in that comes back to it, and nothing is saved" do
    review = make_review(@ada, words: "Rude words.")
    get "/ada-low"
    assert_select "a.web-report-link[href='/ada-low/report']"
    path = "/ada-low/report?#{{ review: review.id, return_to: "/ada-low" }.to_query}"
    get path
    assert_response :ok
    assert_select "form textarea", 0
    assert_select "input[name=return_to][value=?]", path

    post "/ada-low/report", params: { reason: "Not their photo." }
    assert_redirected_to "/ada-low/report?return_to=%2Fada-low"
    assert_equal 0, ProfileReport.count + ReviewReport.count

    sign_in_as(lisa, return_to: path)
    assert_redirected_to path
  end

  test "what can't be reported is not found: an own profile, an own review, a hidden one, another coach's, no such coach" do
    own = Review.create!(coach_profile: @ada, author: lisa, stars: 5)
    hidden = make_review(@ada, words: "Gone.")
    ::Reviews::Hide.call(review: hidden, staff: users(:marcus), reason: "Abuse", now: Time.current)
    elsewhere = make_review(make_coach("Ben Ong"))
    sign_in_as(lisa)
    [ own.id, hidden.id, elsewhere.id, "nope" ].each do |id|
      get "/ada-low/report", params: { review: id }
      assert_response :not_found
    end
    get "/nobody-here/report"
    assert_response :not_found
    post "/ada-low/report", params: { review: own.id }
    assert_response :not_found

    # A form opened before staff hid the review is answered as any other, and keeps nothing.
    post "/ada-low/report", params: { review: hidden.id }
    assert_redirected_to "/ada-low"
    assert_equal 0, ReviewReport.count

    @ada.user.update!(password: "correct-horse")
    sign_in_as(@ada.user)
    get "/ada-low"
    assert_select "a.web-report-link[href='/ada-low/report']", 0
    get "/ada-low/report"
    assert_response :not_found
  end

  test "return_to leads only to the coach's own pages" do
    sign_in_as(lisa)
    %w[https://evil.example //evil.example /account /ada-lowe].each do |elsewhere|
      get "/ada-low/report", params: { return_to: elsewhere }
      assert_select "a.web-head-back[href='/ada-low']"
    end
  end

  test "a review's form, refused and sent again, still reports that review and goes back to the page it came from" do
    theirs = make_review(@ada, name: "Ana Lim", stars: 1, words: "Rude words.")
    sign_in_as(lisa)
    send_form = lambda do |reason|
      form = css_select("main form.web-form").sole
      hidden = form.css("input[type=hidden]").reject { _1["name"] == "authenticity_token" }.to_h { [ _1["name"], _1["value"] ] }
      post form["action"], params: { **hidden, reason: reason }
    end
    get "/ada-low/report", params: { review: theirs.id, return_to: "/ada-low/reviews" }
    send_form.("a" * 301)
    assert_response :unprocessable_entity
    assert_select "h1", "Report this review"
    assert_select ".web-review-words", "Rude words."
    assert_select "a.web-head-back[href='/ada-low/reviews']"
    send_form.("Not about Ada.")
    assert_redirected_to "/ada-low/reviews"
    assert_equal [ [ theirs.id, "Not about Ada." ] ], ReviewReport.pluck(:review_id, :reason)
    assert_equal 0, ProfileReport.count
  end

  test "the form opened again after a report says that it was sent, with the way back and no form" do
    theirs = make_review(@ada, name: "Ana Lim", stars: 1, words: "Rude words.")
    sign_in_as(lisa)
    { {} => "You reported this coach. HiCoach will look at it.", { review: theirs.id } => "You reported this review. HiCoach will look at it." }.each do |what, said|
      post "/ada-low/report", params: { **what, reason: "Not right." }
      get "/ada-low/report", params: { **what, return_to: "/ada-low/reviews" }
      assert_select ".web-detail > p", said
      assert_select "textarea", 0
      assert_select "a.web-button[href='/ada-low/reviews']", "Back"
    end
  end
end
