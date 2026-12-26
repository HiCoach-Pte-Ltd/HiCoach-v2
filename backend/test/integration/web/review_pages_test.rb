require "test_helper"

# Lisa rates Daniel in a browser, hicoach.app/home/reviews/daniel-reyes (spec, "Find a coach, 14 Dec 2026";
# slice 11, piece 4), once Chloe's lesson with him today, 11:00 am to noon, has been taught: from the lesson's
# page and from Daniel's card on Home. She changes the review and deletes it.
class WebReviewPagesTest < ActionDispatch::IntegrationTest
  PAGE = "/home/reviews/daniel-reyes".freeze
  def lesson_path = "/home/lessons/#{lessons(:chloe_today).id}"
  def review = Review.find_by(author: users(:lisa), coach_profile: coach_profiles(:daniel))

  # Lisa's earlier lessons of the sample month are taken out, so Chloe's lesson today is the only one of
  # hers that can have been taught.
  setup { Lesson.where(payer_id: users(:lisa).id).where.not(id: lessons(:chloe_today).id).update_all(status: "cancelled") }

  def as_lisa(at, &)
    travel_to(t(at)) do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
      yield
    end
  end

  test "signed out, the page and its forms go to Home, which asks to sign in" do
    get PAGE
    assert_redirected_to student_home_page_path(return_to: request.path)
    post PAGE, params: { stars: 5 }
    assert_redirected_to "/home"
    delete PAGE
    assert_redirected_to "/home"
    assert_empty Review.all
    follow_redirect!
    assert_includes response.body, "Sign in to see your lessons and your coach."
  end

  test "before the lesson has been taught: no link on the lesson or Home, and the page says why, with the way to book" do
    as_lisa("2026-12-12 11:30") do
      get lesson_path
      assert_not_includes response.body, PAGE
      get "/home"
      assert_not_includes response.body, PAGE

      get PAGE
      assert_response :ok
      assert_includes response.body, "You can rate Daniel once a lesson with Daniel has been taught."
      assert_includes response.body, %(href="/daniel-reyes">Book a lesson</a>)
      assert_not_includes response.body, %(name="stars")

      post PAGE, params: { stars: 5, words: "Lovely." }
      assert_response :unprocessable_entity
      assert_includes response.body, "You can rate Daniel once a lesson with Daniel has been taught."
    end
    assert_empty Review.all
  end

  test "once taught, Lisa rates Daniel from the lesson's page, changes the review, and deletes it" do
    as_lisa("2026-12-12 12:30") do
      get lesson_path
      assert_includes response.body, %(href="#{PAGE}">Rate Daniel<svg)
      get "/home"
      assert_includes response.body, %(href="#{PAGE}"><svg)
      assert_includes response.body, "Rate Daniel</a>"

      get PAGE
      assert_response :ok
      assert_select "fieldset legend", "Your rating"
      assert_select "input[type=radio][name=stars][required]", 5
      assert_select "input[type=radio][checked]", 0
      assert_select "label[for=review-star-4] .web-sr", "4 stars"
      assert_select "label[for=review-star-1] .web-sr", "1 star"
      assert_select "textarea[name=words][maxlength='600']"
      assert_select "button", text: "Delete review", count: 0

      post PAGE, params: { stars: "5", words: "Patient with Chloe." }
      assert_redirected_to PAGE
      follow_redirect!
      assert_includes response.body, "Thanks. Your review of Daniel is saved."
      assert_includes response.body, "You rated Daniel 5 stars. Last changed Sat 12 Dec."
      assert_select "input#review-star-5[checked]"
      assert_select "textarea[name=words]", "Patient with Chloe."
      assert_select "form input[name=_method][value=patch]"
      # Deleting asks first, in a pop-up.
      assert_select "button[popovertarget=review-delete]", "Delete review"
      assert_select "#review-delete[popover]" do
        assert_select "h2", "Delete your review?"
        assert_select "p", "Your stars and words are deleted. This can't be undone."
        assert_select "form input[name=_method][value=delete] ~ button", "Delete review"
        assert_select "button[popovertargetaction=hide]", "Keep it"
      end

      get lesson_path
      assert_includes response.body, %(href="#{PAGE}">Change your review<svg)
      get "/home"
      assert_includes response.body, "Change your review</a>"

      travel 1.minute
      2.times do
        patch PAGE, params: { stars: "3", words: "" }
        assert_redirected_to PAGE
      end
      follow_redirect!
      assert_includes response.body, "Your review is changed."
      assert_includes response.body, "You rated Daniel 3 stars."
      assert_equal [ 3, nil ], [ review.stars, review.words ]
      assert_equal 1, Review.count
      assert_equal 1, Notification.where(kind: "review_left").count

      2.times do
        delete PAGE
        assert_redirected_to PAGE
      end
      follow_redirect!
      assert_includes response.body, "Your review of Daniel is deleted."
      assert_select "input[type=radio][checked]", 0
      assert_nil review
    end
  end

  test "an older tab changes only what was changed on it: a name hidden since stays hidden" do
    as_lisa("2026-12-12 12:30") do
      post PAGE, params: { stars: "4", words: "Clear drills.\r\nOn time.", anonymous: "0" }
      get PAGE
      older = css_select("form.web-review input[type=hidden][name^=shown_]").to_h { [ _1["name"], _1["value"] ] }
      assert_equal({ "shown_stars" => "4", "shown_words" => "Clear drills.\nOn time.", "shown_anonymous" => "0" }, older)

      # In another tab, then in the older one: the words, and then the stars.
      patch PAGE, params: { **older, stars: "4", words: older["shown_words"], anonymous: "1" }
      patch PAGE, params: { **older, stars: "4", words: "Clear drills.", anonymous: "0" }
      patch PAGE, params: { **older, stars: "5", words: "Clear drills.\r\nOn time.", anonymous: "0" }
      assert_equal [ 5, "Clear drills.", true ], [ review.stars, review.words, review.anonymous ]

      # Refused, the page still knows what it opened with.
      patch PAGE, params: { **older, stars: "4", words: "a" * 601, anonymous: "0" }
      assert_response :unprocessable_entity
      assert_select "input[type=hidden][name=shown_words]" do |shown|
        assert_equal older["shown_words"], shown.sole["value"]
      end

      # Unticked on a page that showed it ticked, the name comes back.
      patch PAGE, params: { **older, shown_anonymous: "1", stars: "4", words: older["shown_words"], anonymous: "0" }
      assert_not review.anonymous
    end
  end

  test "Lisa posts anonymously, the box says so when she comes back, and Daniel's pages read A student" do
    as_lisa("2026-12-12 12:30") do
      get PAGE
      assert_select "input[type=checkbox][name=anonymous][aria-describedby=review-anonymous-hint]:not([checked])"
      assert_select ".web-check", "Post anonymously"
      assert_select "#review-anonymous-hint", "Daniel and everyone else see \"A student\" in place of your name. HiCoach staff can still see who wrote it."

      post PAGE, params: { anonymous: "1", words: "No stars picked." }
      assert_response :unprocessable_entity
      assert_select "input[type=checkbox][name=anonymous][checked]"

      post PAGE, params: { stars: "4", anonymous: "1" }
      get PAGE
      assert_select "input[type=checkbox][name=anonymous][checked]"
      [ "/daniel-reyes", "/daniel-reyes/reviews" ].each do |path|
        get path
        assert_equal [ "A student" ], css_select(".web-review-author").map(&:text)
        assert_not_includes css_select(".web-review-item").to_s, "Lisa"
      end

      # The box cleared: the form sends its hidden "0".
      get PAGE
      assert_select "form input[type=hidden][name=anonymous][value='0']"
      patch PAGE, params: { stars: "4", anonymous: "0" }
      get "/daniel-reyes/reviews"
      assert_equal [ "Lisa M." ], css_select(".web-review-author").map(&:text)
    end
  end

  test "a refused save shows the reason with what was picked and typed, and saves nothing" do
    as_lisa("2026-12-12 12:30") do
      post PAGE, params: { words: "No stars picked." }
      assert_response :unprocessable_entity
      assert_select "p#review-error[role=alert]", "Pick 1 to 5 stars."
      assert_select "fieldset.web-stars[aria-describedby=review-error]"
      assert_select "textarea[name=words]", "No stars picked."

      post PAGE, params: { stars: "4", words: "a" * 601 }
      assert_response :unprocessable_entity
      assert_select "p.web-error", "Keep your review to 600 characters."
      assert_select "input#review-star-4[checked]"
      assert_select "textarea[name=words]", "a" * 601
    end
    assert_empty Review.all
  end

  test "a coach who isn't there, or whose account is switched off, is not found" do
    as_lisa("2026-12-12 12:30") do
      get "/home/reviews/nobody-here"
      assert_response :not_found
      users(:daniel).update_columns(switched_off_at: Time.current)
      get PAGE
      assert_response :not_found
      post PAGE, params: { stars: 5 }
      assert_response :not_found
    end
    assert_empty Review.all
  end

  test "Lisa can still delete her review once Daniel's account is switched off" do
    as_lisa("2026-12-12 12:30") do
      post PAGE, params: { stars: "4" }
      users(:daniel).update_columns(switched_off_at: Time.current)
      delete PAGE
      assert_redirected_to "/home"
    end
    assert_empty Review.all
  end

  test "a change that is refused comes back with what was picked and typed, not the review as saved, and the review stays" do
    as_lisa("2026-12-12 12:30") do
      post PAGE, params: { stars: "5", words: "Patient with Chloe.", anonymous: "0" }
      patch PAGE, params: { stars: "2", words: "b" * 601, anonymous: "1" }
      assert_response :unprocessable_entity
      assert_equal [ "review-star-2" ], css_select("input[name=stars][checked]").map { _1["id"] }
      assert_select "textarea[name=words]", "b" * 601
      assert_select "input[type=checkbox][name=anonymous][checked]"
      assert_equal [ 5, "Patient with Chloe.", false ], [ review.stars, review.words, review.anonymous ]

      patch PAGE, params: { stars: "2", words: "b" * 601, anonymous: "0" }
      assert_select "input[type=checkbox][name=anonymous]:not([checked])"
    end
  end

  test "hiding her name on a review that shows it says that Daniel may have seen it already" do
    seen = /Daniel may already have seen your name on this review\./
    as_lisa("2026-12-12 12:30") do
      get PAGE
      assert_select "#review-anonymous-hint", { text: seen, count: 0 }
      post PAGE, params: { stars: "5", anonymous: "0" }
      get PAGE
      assert_select "#review-anonymous-hint", seen
      patch PAGE, params: { stars: "5", anonymous: "1" }
      get PAGE
      assert_select "#review-anonymous-hint", { text: seen, count: 0 }
    end
  end
end
