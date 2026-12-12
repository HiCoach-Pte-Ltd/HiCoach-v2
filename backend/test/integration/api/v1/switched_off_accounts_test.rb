require "test_helper"
require "minitest/mock"

# A switched-off account at each door of the API (spec, "Accounts that are switched off"): every way
# of signing in, a token handed out before, and other people booking or being booked with it.
class Api::V1::SwitchedOffAccountsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  SENTENCE = "This account has been switched off. Write to HiCoach if you think this is a mistake.".freeze
  BOOKING = "/api/v1/student/coaches/daniel-reyes/booking".freeze

  setup { ActionMailer::Base.deliveries.clear }

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def switch_off(user) = user.update_columns(switched_off_at: Time.current)
  def switch_on(user) = user.update_columns(switched_off_at: nil)
  def error_code = response.parsed_body.dig("error", "code")

  def assert_switched_off(status)
    assert_response status
    assert_equal({ "code" => "account_switched_off", "message" => SENTENCE }, response.parsed_body["error"])
    assert_nil response.parsed_body["token"]
  end

  def password_sign_in(email, password) = post("/api/v1/sessions", params: { email: email, password: password }, as: :json)

  def google(claims)
    Identity::GoogleToken.stub(:verify, { name: "Someone", hd: nil }.merge(claims)) do
      post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
    end
  end

  def apple(claims)
    Identity::AppleToken.stub(:verify, claims) { post "/api/v1/sessions/apple", params: { identity_token: "x" }, as: :json }
  end

  def emailed_code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]

  test "the right password is refused with the sentence and no token; a wrong one gets the usual answer" do
    switch_off(lisa)

    password_sign_in(lisa.email, "correct-horse")
    assert_switched_off :forbidden
    assert_equal 0, lisa.allowlisted_jwts.count

    password_sign_in(lisa.email, "not-her-password")
    assert_equal [ 401, "invalid_login", "Email or password is not right." ],
                 [ response.status, error_code, response.parsed_body.dig("error", "message") ]
  end

  test "Google and Apple sign-in to a switched-off account are refused" do
    lisa.update_columns(google_uid: "g-lisa", apple_uid: "a-lisa")
    switch_off(lisa)

    google(uid: "g-lisa", email: lisa.email)
    assert_switched_off :forbidden
    apple(uid: "a-lisa", email: nil)
    assert_switched_off :forbidden
    assert_equal 0, lisa.allowlisted_jwts.count
  end

  test "signing up with a switched-off account's email makes no second account and links nothing" do
    priya = users(:priya)
    switch_off(priya)

    assert_no_difference("User.count") do
      google(uid: "g-new", email: "Priya@Example.sg", hd: "example.sg")
      assert_switched_off :forbidden
      apple(uid: "a-new", email: priya.email)
      assert_switched_off :forbidden
    end
    assert_equal [ nil, nil ], priya.reload.values_at(:google_uid, :apple_uid)
  end

  test "a sign-in that was waiting for its emailed code ends, and signing in again says why" do
    tom = User.create!(email: "tom@oldclub.example", name: "Tom Lee", v1_google_uid: "g-tom")
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    assert_equal [ 409, "email_code_needed" ], [ response.status, error_code ]
    confirmation = response.parsed_body.dig("error", "confirmation")
    perform_enqueued_jobs { post "/api/v1/sign_in_codes", params: { confirmation: confirmation }, as: :json }
    code = emailed_code
    switch_off(tom)
    ActionMailer::Base.deliveries.clear

    perform_enqueued_jobs { post "/api/v1/sign_in_codes", params: { confirmation: confirmation }, as: :json }
    assert_equal [ 422, "sign_in_again" ], [ response.status, error_code ]
    assert_empty ActionMailer::Base.deliveries

    post "/api/v1/sign_in_codes/finish", params: { confirmation: confirmation, code: code }, as: :json
    assert_equal [ 422, "sign_in_again" ], [ response.status, error_code ]
    assert_nil tom.reload.google_uid

    google(uid: "g-tom", email: "tom.lee@newmail.example")
    assert_switched_off :forbidden
  end

  test "forgotten password answers a switched-off account as it answers anyone, and sends nothing" do
    switch_off(lisa)

    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: lisa.email }, as: :json }
    answer = [ response.status, response.parsed_body ]
    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: "nobody@example.sg" }, as: :json }

    assert_equal [ 202, answer ], [ response.status, [ response.status, response.parsed_body ] ]
    assert_empty ActionMailer::Base.deliveries
  end

  test "a reset code sent before the account was switched off sets no password and signs nobody in" do
    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: lisa.email }, as: :json }
    code = emailed_code
    switch_off(lisa)

    post "/api/v1/password_resets/finish", params: { email: lisa.email, code: code, password: "new-horse-battery" }, as: :json
    assert_switched_off :forbidden

    switch_on(lisa)
    password_sign_in(lisa.email, "new-horse-battery")
    assert_response :unauthorized
    password_sign_in(lisa.email, "correct-horse")
    assert_response :created
  end

  test "a token from before stops working at the next request, on every kind of endpoint" do
    coach = auth(:daniel)
    student = auth(:lisa)
    switch_off(users(:daniel))
    switch_off(lisa)

    [ [ :get, "/api/v1/me", coach ], [ :get, "/api/v1/coach/home", coach ], [ :post, "/api/v1/live_ticket", coach ],
      [ :get, "/api/v1/student/home", student ], [ :delete, "/api/v1/session", student ] ].each do |verb, path, headers|
      send(verb, path, headers: headers)
      assert_switched_off :unauthorized
    end

    patch "/api/v1/me", params: { whatsapp_number: "+6590000000" }, headers: student, as: :json
    assert_switched_off :unauthorized
    assert_equal "+6591230006", lisa.reload.whatsapp_number
  end

  test "switched on again, the account opens as before" do
    headers = auth(:lisa)
    switch_off(lisa)
    get "/api/v1/me", headers: headers
    assert_switched_off :unauthorized

    switch_on(lisa)
    get "/api/v1/me", headers: headers
    assert_response :ok
    password_sign_in(lisa.email, "correct-horse")
    assert_response :created
  end

  test "a switched-off coach is not found by the student booking endpoints, and is not offered on the student's home" do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachProfileOldSlug.create!(coach_profile: daniel, slug: "coach-daniel")
    headers = auth(:lisa)
    get BOOKING, headers: headers
    assert_response :ok
    get "/api/v1/student/home", headers: headers
    assert_includes response.parsed_body["coaches"].pluck("slug"), "daniel-reyes"

    switch_off(users(:daniel))

    [ BOOKING, "#{BOOKING}/custom", "#{BOOKING}/details", "/api/v1/student/coaches/coach-daniel/booking" ].each do |path|
      get path, headers: headers
      assert_equal [ 404, "not_found" ], [ response.status, error_code ], path
    end
    assert_no_difference("Lesson.count") do
      post BOOKING, params: { times: [ "2026-12-13T09:00:00+08:00" ], length: 60, location_name: "Kallang" }, headers: headers, as: :json
    end
    assert_equal [ 404, "not_found" ], [ response.status, error_code ]
    get "/api/v1/student/home", headers: headers
    assert_not_includes response.parsed_body["coaches"].pluck("slug"), "daniel-reyes"
  end

  test "a coach can't send a new lesson or package to a switched-off student or parent, and still can to others" do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    CoachStudent.find_or_create_by!(coach_profile: daniel, payer: users(:priya), learner: learners(:priya)) { _1.joined_on = Date.new(2026, 9, 1) }
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 75_000)
    headers = auth(:daniel)
    lesson = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false, place_chosen_by: "coach",
               location_name: "Condo court, East Coast", court_booker: "student" }
    refused = [ 409, "person_switched_off", "This person's account is switched off." ]
    # Lisa pays for Chloe, who has no login of her own; Priya learns and pays herself.
    switch_off(lisa)
    switch_off(users(:priya))

    [ { learner_id: learners(:chloe).id, payer_id: lisa.id }, { learner_id: learners(:priya).id, payer_id: users(:priya).id } ].each do |student|
      assert_no_difference([ "LessonLink.count", "Lesson.count", "PackageLink.count" ]) do
        post "/api/v1/coach/lesson_links", params: lesson.merge(student: student), headers: headers, as: :json
        assert_equal refused, [ response.status, error_code, response.parsed_body.dig("error", "message") ]
        post "/api/v1/coach/package_links", params: { package_id: package.id, student: student }, headers: headers, as: :json
        assert_equal refused, [ response.status, error_code, response.parsed_body.dig("error", "message") ]
      end
    end

    post "/api/v1/coach/lesson_links", params: lesson.merge(student: { new: true }), headers: headers, as: :json
    assert_response :created
  end
end
