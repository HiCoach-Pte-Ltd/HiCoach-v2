require "test_helper"
require "minitest/mock"

# A switched-off account at each door of the API (spec, "Accounts that are switched off"): every way
# of signing in, a token handed out before, and other people booking or being booked with it.
class Api::V1::SwitchedOffAccountsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  SENTENCE = "This account has been switched off. Write to hello@hicoach.app if you think this is a mistake.".freeze
  BOOKING = "/api/v1/student/coaches/daniel-reyes/booking".freeze

  setup { ActionMailer::Base.deliveries.clear }

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def switch_off(user) = user.update_columns(switched_off_at: Time.current)
  def switch_on(user) = user.update_columns(switched_off_at: nil)
  # As staff do it in the admin panel.
  def staff_switch_off(user) = Admin::AccountSwitches.off(user, reason: "Asked to be shut out", by: users(:marcus), now: Time.current)
  def staff_switch_on(user) = Admin::AccountSwitches.on(user, by: users(:marcus), now: Time.current)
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

  test "switching off ends a token for good: told why while off, and switched on again the person signs in afresh" do
    headers = auth(:lisa)
    staff_switch_off(lisa)
    get "/api/v1/me", headers: headers
    assert_switched_off :unauthorized

    staff_switch_on(lisa)
    get "/api/v1/me", headers: headers
    assert_equal [ 401, "unauthorized" ], [ response.status, error_code ]
    password_sign_in(lisa.email, "correct-horse")
    assert_response :created
    get "/api/v1/me", headers: bearer(response.parsed_body["token"])
    assert_response :ok
  end

  test "only a token HiCoach signed is told the account is switched off" do
    token = sign_in(:lisa)
    staff_switch_off(lisa)

    get "/api/v1/me", headers: bearer("#{token[0..-6]}AAAAA")
    assert_equal [ 401, "unauthorized" ], [ response.status, error_code ]
    get "/api/v1/me", headers: bearer("not-a-token")
    assert_equal [ 401, "unauthorized" ], [ response.status, error_code ]
    travel 31.days
    get "/api/v1/me", headers: bearer(token)
    assert_equal [ 401, "account_switched_off" ], [ response.status, error_code ]
    travel 1.year
    get "/api/v1/me", headers: bearer(token)
    assert_equal [ 401, "sign_in_ran_out" ], [ response.status, error_code ], "a token that has run out doesn't say it is switched off"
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

  test "a student's credit with a switched-off coach stays on Home, with words in place of booking" do
    travel_to t("2026-12-12 08:45")
    headers = auth(:lisa)
    CreditBatch.create!(payer: lisa, coach_profile: daniel, sport: sports(:tennis), source: "package", minutes: 180,
                        added_at: Time.current, expires_on: Date.new(2027, 10, 1))
    get "/api/v1/student/home", headers: headers
    before = response.parsed_body["coaches"].find { _1["slug"] == "daniel-reyes" }
    assert_nil before["closed_line"]
    assert_equal [ "3 h of credit until 1 Oct 2027" ], before["credit_lines"]

    switch_off(users(:daniel))

    get "/api/v1/student/home", headers: headers
    coach = response.parsed_body["coaches"].find { _1["slug"] == "daniel-reyes" }
    assert_equal before["credit_lines"], coach["credit_lines"]
    assert_equal "This coach isn't taking bookings on HiCoach right now.", coach["closed_line"]
    get BOOKING, headers: headers
    assert_response :not_found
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

  test "a coach can't send a new lesson to a student whose own login is switched off, though the parent who pays is on" do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    chloe = User.create!(email: "chloe.moh@example.sg", name: "Chloe Moh", password: "correct-horse", roles: [ "student" ])
    learners(:chloe).update!(user: chloe)
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    headers = auth(:daniel)
    listed = lambda do
      get "/api/v1/coach/students", params: { query: "chloe" }, headers: headers
      response.parsed_body["students"].map { _1["learner_id"] }
    end
    assert_equal [ learners(:chloe).id ], listed.call

    switch_off(chloe)
    assert_empty listed.call
    assert_no_difference([ "LessonLink.count", "Lesson.count" ]) do
      post "/api/v1/coach/lesson_links", headers: headers, as: :json,
                                         params: { student: { learner_id: learners(:chloe).id, payer_id: lisa.id }, starts_at: "2026-12-16T08:00:00+08:00",
                                                   duration_minutes: 60, repeats: false, place_chosen_by: "coach",
                                                   location_name: "Condo court, East Coast", court_booker: "student" }
      assert_equal [ 409, "person_switched_off" ], [ response.status, error_code ]
    end
  end

  test "a coach can't send a message or any card into the chat of a switched-off person; what was written stays" do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    chat = Conversation.create!(coach_profile: daniel, person: lisa)
    Chat::Post.new(chat, sender: lisa, as: "student", text: "See you at 11.").call
    headers = auth(:daniel)
    lesson = { student: { new: true }, starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
               place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student" }
    refused = [ 409, "person_switched_off", "This person's account is switched off." ]
    switch_off(lisa)

    assert_no_difference([ "Message.count", "LessonLink.count", "Lesson.count" ]) do
      # A lesson form with its time missing is told the same: the person is looked at before the form.
      [ [ "lesson_card", lesson ], [ "lesson_card", lesson.except(:starts_at) ], [ "messages", { text: "Hello" } ],
        [ "messages", { card: "booking_page" } ] ].each do |path, body|
        post "/api/v1/coach/conversations/#{chat.id}/#{path}", params: body, headers: headers, as: :json
        assert_equal refused, [ response.status, error_code, response.parsed_body.dig("error", "message") ], body.keys.join(",")
      end
    end
    get "/api/v1/coach/conversations/#{chat.id}", headers: headers
    assert_response :ok
    assert_includes response.body, "See you at 11."

    switch_on(lisa)
    post "/api/v1/coach/conversations/#{chat.id}/lesson_card", params: lesson, headers: headers, as: :json
    assert_response :created
  end

  test "a coach can't accept an earlier request from a switched-off person, once or weekly, and can still decline" do
    travel_to t("2026-12-12 08:45")
    headers = auth(:daniel)
    request = lessons(:james_wu_request)
    weekly = recurring_series(:sarah_koh_wednesdays)
    refused = [ 409, "person_switched_off", "This person's account is switched off." ]
    switch_off(request.payer)
    switch_off(weekly.payer)

    post "/api/v1/coach/bookings/#{request.id}/accept", headers: headers, as: :json
    assert_equal refused, [ response.status, error_code, response.parsed_body.dig("error", "message") ]
    assert_equal "waiting_for_coach", request.reload.status
    post "/api/v1/coach/series/#{weekly.id}/accept", headers: headers, as: :json
    assert_equal refused, [ response.status, error_code, response.parsed_body.dig("error", "message") ]
    assert_equal "waiting_for_coach", weekly.reload.status

    post "/api/v1/coach/bookings/#{request.id}/decline", headers: headers, as: :json
    assert_response :ok
    assert_equal "declined", request.reload.status
    post "/api/v1/coach/series/#{weekly.id}/decline", headers: headers, as: :json
    assert_response :ok
  end
end
