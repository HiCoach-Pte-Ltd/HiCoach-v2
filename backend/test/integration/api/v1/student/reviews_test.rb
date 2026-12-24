require "test_helper"

# Lisa rates Daniel in the app (slice 11, piece 6a), under /api/v1/student/coaches/daniel-reyes/review, once
# Chloe's lesson with him today, 11:00 am to noon, has been taught: the rate screen, saving, changing and
# deleting her review, every review of him that shows, and "Rate Daniel" on the lesson's screen and on Home.
class StudentReviewsApiTest < ActionDispatch::IntegrationTest
  include ExampleMatching

  REVIEW = "/api/v1/student/coaches/daniel-reyes/review".freeze
  REVIEWS = "/api/v1/student/coaches/daniel-reyes/reviews".freeze
  NOT_YET = "You can rate Daniel once a lesson with Daniel has been taught.".freeze

  def daniel = coach_profiles(:daniel)
  def lisas_review = Review.find_by(author: users(:lisa), coach_profile: daniel)

  # Lisa's earlier lessons of the sample month are taken out, so Chloe's lesson today is the only one of hers
  # that can have been taught.
  setup do
    Lesson.where(payer_id: users(:lisa).id).where.not(id: lessons(:chloe_today).id).update_all(status: "cancelled")
    travel_to t("2026-12-12 12:30")
  end

  def ask(path = REVIEW, params: {})
    get path, params: params, headers: auth(:lisa)
    response.parsed_body
  end

  def put_review(params, headers: auth(:lisa))
    put REVIEW, params: params, headers: headers, as: :json
    response.parsed_body
  end

  def assert_refused(status, code, message)
    assert_response status
    assert_equal({ "code" => code, "message" => message }, response.parsed_body["error"])
  end

  test "signed out, every endpoint answers 401 and nothing is saved" do
    get REVIEW
    assert_response :unauthorized
    put REVIEW, params: { stars: 5 }, as: :json
    assert_response :unauthorized
    delete REVIEW
    assert_response :unauthorized
    get REVIEWS
    assert_response :unauthorized
    assert_empty Review.all
  end

  test "the rate screen before a review: the coach, the labels and the five stars" do
    screen = ask
    assert_response :ok
    assert_matches_example "student_review.json", screen
    assert_equal [ "Rate Daniel", true, nil, nil ], screen.values_at("title", "allowed", "refusal", "review")
    assert_equal({ "slug" => "daniel-reyes", "name" => "Daniel Reyes", "first_name" => "Daniel" }, screen["coach"].except("photo_url"))
    assert_equal [ [ 1, "1 star" ], [ 2, "2 stars" ], [ 3, "3 stars" ], [ 4, "4 stars" ], [ 5, "5 stars" ] ],
                 screen["star_choices"].map { _1.values_at("value", "spoken") }
    assert_equal [ "Your rating", "A few words, if you like", "Up to 600 characters.", 600, "Save review", "Delete review" ],
                 screen.values_at("stars_legend", "words_label", "words_hint", "words_max", "save_label", "delete_label")
  end

  test "before the lesson has been taught: the refusal with the way to book, and a save is refused" do
    travel_to t("2026-12-12 11:30")
    screen = ask
    assert_response :ok
    assert_equal false, screen["allowed"]
    assert_equal({ "line" => NOT_YET, "book_label" => "Book a lesson", "booking" => "daniel-reyes" }, screen["refusal"])

    put_review({ stars: 5, words: "Lovely." })
    assert_refused 409, "review_not_allowed", NOT_YET
    assert_empty Review.all
  end

  test "Lisa saves, changes and deletes her review; the same request twice keeps one review" do
    saved = put_review({ stars: 5, words: "Patient with Chloe." })
    assert_response :ok
    assert_equal "Thanks. Your review of Daniel is saved.", saved["notice"]
    assert_equal({ "stars" => 5, "words" => "Patient with Chloe.", "anonymous" => false, "written_line" => "You rated Daniel 5 stars. Last changed Sat 12 Dec." },
                 saved.dig("screen", "review"))
    assert_matches_example "student_review_saved.json", saved

    assert_same_when_sent_again
    travel 1.minute
    2.times do
      changed = put_review({ stars: 3, words: "" })
      assert_response :ok
      assert_equal "Your review is changed.", changed["notice"]
      assert_equal({ "stars" => 3, "words" => nil, "anonymous" => false, "written_line" => "You rated Daniel 3 stars. Last changed Sat 12 Dec." },
                   changed.dig("screen", "review"))
    end
    assert_equal [ 1, 3, nil ], [ Review.count, lisas_review.stars, lisas_review.words ]
    assert_equal 1, Notification.where(kind: "review_left").count

    2.times do
      delete REVIEW, headers: auth(:lisa)
      assert_response :ok
      assert_equal "Your review of Daniel is deleted.", response.parsed_body["notice"]
      assert_nil response.parsed_body.dig("screen", "review")
      assert_equal true, response.parsed_body.dig("screen", "allowed")
    end
    assert_nil lisas_review
  end

  test "Lisa posts anonymously: only her own rate screen says so, everyone reads A student" do
    hint = "Daniel and everyone else see \"A student\" in place of your name. HiCoach staff can still see who wrote it."
    assert_equal [ "Post anonymously", hint ], ask.values_at("anonymous_label", "anonymous_hint")
    put_review({ stars: 4, words: "Clear drills." })
    assert_equal "#{hint} Daniel may already have seen your name on this review.", ask["anonymous_hint"]

    saved = put_review({ stars: 4, words: "Clear drills.", anonymous: true })
    assert_equal [ true, hint ], [ saved.dig("screen", "review", "anonymous"), saved.dig("screen", "anonymous_hint") ]
    kept = put_review({ stars: 3, words: "Clear drills." })
    assert_equal true, kept.dig("screen", "review", "anonymous"), "an older app doesn't send the choice"

    [ [ REVIEWS, :lisa ], [ "/api/v1/student/coaches/daniel-reyes/booking", :lisa ], [ "/api/v1/coach/reviews", :daniel ] ].each do |path, who|
      get path, headers: auth(who)
      assert_response :ok
      review = response.parsed_body["reviews"].sole
      assert_equal [ "A student", 3 ], review.values_at("author", "stars")
      assert_empty review.keys - %w[id author stars stars_spoken words changed report can_report reported_line]
      assert_no_match(/Lisa|Moh|#{users(:lisa).id}/, review.to_json)
    end

    # An older phone changes the stars, still showing the name: it stays hidden, and so do the words.
    older = put_review({ stars: 5, words: "Good.", anonymous: false, changed: %w[stars] })
    assert_equal [ 5, true ], older.dig("screen", "review").values_at("stars", "anonymous")
    assert_not_equal "Good.", older.dig("screen", "review", "words")
    assert_equal false, put_review({ stars: 3, anonymous: false }).dig("screen", "review", "anonymous")
    assert_equal "Lisa M.", ask(REVIEWS)["reviews"].sole["author"]
  end

  test "refused stars and words come back in the server's words, and nothing is saved" do
    put_review({ words: "No stars picked." })
    assert_refused 422, "review_stars", "Pick 1 to 5 stars."
    put_review({ stars: 6 })
    assert_refused 422, "review_stars", "Pick 1 to 5 stars."
    put_review({ stars: 4, words: "a" * 601 })
    assert_refused 422, "review_words", "Keep your review to 600 characters."
    assert_empty Review.all
  end

  test "every call acts on the signed-in login's own review, never another's" do
    priyas = Review.create!(coach_profile: daniel, author: users(:priya), stars: 2, words: "Late twice.")
    assert_nil ask["review"], "Priya's review isn't Lisa's to change"

    put_review({ stars: 5, id: priyas.id, author_id: users(:priya).id })
    assert_response :ok
    priyas.reload
    assert_equal [ 2, "Late twice." ], [ priyas.stars, priyas.words ]
    assert_equal 5, lisas_review.stars

    delete REVIEW, params: { id: priyas.id }, headers: auth(:lisa)
    assert_response :ok
    assert Review.exists?(priyas.id)
    assert_nil lisas_review
  end

  test "a coach who isn't there, or whose account is switched off, is not found; a review of them can still be deleted" do
    get "/api/v1/student/coaches/nobody-here/review", headers: auth(:lisa)
    assert_refused 404, "not_found", Copy.refusal("coach_not_found")
    put_review({ stars: 4 })
    users(:daniel).update_columns(switched_off_at: Time.current)

    get REVIEW, headers: auth(:lisa)
    assert_response :not_found
    assert_equal "That coach's page isn't open.", response.parsed_body.dig("error", "message")
    put_review({ stars: 2 })
    assert_response :not_found
    get REVIEWS, headers: auth(:lisa)
    assert_response :not_found
    assert_equal 4, lisas_review.stars

    delete REVIEW, headers: auth(:lisa)
    assert_response :ok
    assert_equal({ "notice" => "Your review of Daniel is deleted.", "screen" => nil }, response.parsed_body)
    assert_nil lisas_review
  end

  test "every review that shows, the last changed first, 20 a page, with the rating" do
    reviews = (1..21).map do |n|
      author = User.create!(name: "Ana#{n} Tan", email: "ana#{n}@example.sg", roles: [])
      Review.create!(coach_profile: daniel, author: author, stars: 4, words: ("Clear drills." if n == 1), updated_at: Time.current - n.hours)
    end
    hidden = Review.create!(coach_profile: daniel, author: users(:priya), stars: 1, hidden_at: Time.current, hidden_by: users(:marcus), hidden_reason: "Abuse")

    first = ask(REVIEWS)
    assert_response :ok
    assert_matches_example "student_reviews.json", first
    assert_equal [ "Reviews", 1, 2, "Older reviews" ], first.values_at("heading", "page", "next_page", "older_label")
    assert_equal({ "line" => "4.0 (21 reviews)", "spoken" => "Rated 4.0 out of 5 from 21 reviews", "average" => "4.0", "count" => 21 }, first["rating"])
    assert_equal reviews.first(20).map(&:id), first["reviews"].map { _1["id"] }
    assert_equal({ "id" => reviews.first.id, "author" => "Ana1 T.", "stars" => 4, "stars_spoken" => "4 out of 5 stars",
                   "words" => "Clear drills.", "changed" => "Sat 12 Dec",
                   "can_report" => true, "reported_line" => nil }, first["reviews"].first)

    last = ask(REVIEWS, params: { page: 2 })
    assert_equal [ [ reviews.last.id ], 2, nil ], [ last["reviews"].map { _1["id"] }, last["page"], last["next_page"] ]
    assert_not_includes (first["reviews"] + last["reviews"]).map { _1["id"] }, hidden.id
  end

  test "with no reviews: No reviews yet and no next page" do
    body = ask(REVIEWS)
    assert_equal [ "No reviews yet", [], nil ], [ body.dig("rating", "line"), body["reviews"], body["next_page"] ]
  end

  test "Rate Daniel on a taught lesson's screen and on Home, Change your review once written; nothing before" do
    lesson = "/api/v1/student/lessons/#{lessons(:chloe_today).id}"
    travel_to(t("2026-12-12 11:30")) do
      assert_nil ask(lesson)["review"]
      assert_nil ask("/api/v1/student/home")["coaches"].first["review"]
    end

    assert_equal({ "label" => "Rate Daniel", "slug" => "daniel-reyes" }, ask(lesson)["review"])
    assert_equal({ "label" => "Rate Daniel", "slug" => "daniel-reyes" }, ask("/api/v1/student/home")["coaches"].first["review"])
    put_review({ stars: 4 })
    assert_equal "Change your review", ask(lesson).dig("review", "label")
    assert_equal "Change your review", ask("/api/v1/student/home")["coaches"].first.dig("review", "label")
  end

  test "a lesson that wasn't taught has no link, even while Lisa may rate Daniel" do
    lessons(:chloe_dec_19).update_columns(status: "confirmed")
    assert_equal "Rate Daniel", ask("/api/v1/student/home")["coaches"].first.dig("review", "label")
    assert_nil ask("/api/v1/student/lessons/#{lessons(:chloe_dec_19).id}")["review"]
  end
end
