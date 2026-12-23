require "test_helper"

# A weekly request's own page in the app (piece A6, server part): hicoach.app's /home/requests/:id as JSON, and taking
# it back. Sat 12 Dec 2026, 8:45 am. Lisa Moh asked Daniel for her daughter Chloe's Wednesdays at 7:00 am from 16 Dec.
class StudentWeeklyRequestsApiTest < ActionDispatch::IntegrationTest
  include ExampleMatching

  setup { travel_to t("2026-12-12 08:45") }

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def asked
    @asked ||= RecurringSeries.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:chloe),
                                       payer: users(:lisa), weekday: 3, start_minute: 420, duration_minutes: 60, starts_on: Date.new(2026, 12, 16),
                                       location_name: "Condo court, East Coast", court_booker: "student", status: "waiting_for_coach",
                                       rate_cents: 8000, student_note_for_coach: "Before school")
  end

  def path(series = asked, action = nil) = [ "/api/v1/student/weekly_requests/#{series.id}", action ].compact.join("/")

  def tom_headers
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  test "the asker reads the page with hicoach.app's words" do
    get path, headers: auth(:lisa)
    assert_response :ok
    body = response.parsed_body
    assert_matches_example "student_weekly_request.json", body
    assert_equal [ asked.id, "Waiting for Daniel", false, "Wednesdays at 7:00 am", "Tennis with Daniel", "Chloe, 1 h" ],
                 body.values_at("id", "status", "booked", "when", "title", "who")
    assert_equal [ "Daniel has until Wed 16 Dec, 6:00 am to answer. If someone else is confirmed for this time first, you'll be told and can pick another time." ],
                 body["lines"]
    assert_equal "daniel-reyes", body.dig("coach", "slug")
    assert_equal [ [ "First lesson", "Wed 16 Dec" ], [ "Place", "Condo court, East Coast" ], [ "Court", "You book it" ], [ "Price", "S$80 a lesson" ] ],
                 body["rows"].map { _1.values_at("label", "value") }
    assert_equal [ { "label" => "From you", "text" => "Before school" } ], body["notes"]
    assert_equal [ "Message", "Daniel's page", "Take back request" ], body["buttons"].values_at("message", "coach_page", "take_back")

    users(:daniel).update_columns(switched_off_at: Time.current)
    get path, headers: auth(:lisa)
    assert_nil response.parsed_body["buttons"].fetch("message"), "the chat of a switched-off coach is not found"
    assert_nil response.parsed_body["buttons"].fetch("coach_page"), "nor their page"
  end

  test "a distance charge has its own row, as on a lesson's page" do
    asked.update!(surcharge_cents: 3000)
    get path, headers: auth(:lisa)
    assert_equal [ [ "Distance charge", "S$30 a lesson" ], [ "Price", "S$80 a lesson" ] ],
                 response.parsed_body["rows"].map { _1.values_at("label", "value") }.last(2)
  end

  test "the other parent of the child reads it and takes it back" do
    headers = tom_headers
    get path, headers: headers
    assert_response :ok
    assert_equal "Take back request", response.parsed_body.dig("buttons", "take_back")
    assert_equal [ [ "Court", "Lisa books it" ], [ "Paid by", "Lisa Moh" ], [ "Price", "S$80 a lesson" ] ],
                 response.parsed_body["rows"].map { _1.values_at("label", "value") }.last(3)
    assert_equal [ { "label" => "From Lisa", "text" => "Before school" } ], response.parsed_body["notes"]
    post path(asked, "take_back"), headers: headers, as: :json
    assert_response :ok
    assert_equal "cancelled", asked.reload.status
  end

  test "taking it back works once, and the page then reads Not booked without the button" do
    post path(asked, "take_back"), headers: auth(:lisa), as: :json
    assert_response :ok
    body = response.parsed_body
    assert_equal "You took your request back. Nothing is charged.", body["notice"]
    assert_equal [ "Not booked", "This request is no longer waiting.", nil ],
                 [ body.dig("weekly_request", "status"), body.dig("weekly_request", "lines", 0), body.dig("weekly_request", "buttons", "take_back") ]
    assert_equal "cancelled", asked.reload.status

    post path(asked, "take_back"), headers: auth(:lisa), as: :json
    assert_response :conflict
    assert_equal "not_waiting", response.parsed_body.dig("error", "code")

    get path, headers: auth(:lisa)
    assert_response :ok
    assert_equal "Not booked", response.parsed_body["status"]
  end

  test "an accepted request still reads, as Booked, and can't be taken back" do
    asked.update!(status: "active")
    get path, headers: auth(:lisa)
    assert_equal [ "Booked", true, "Daniel accepted. The lessons are on the Lessons tab." ], response.parsed_body.values_at("status", "booked").push(response.parsed_body.dig("lines", 0))
    post path(asked, "take_back"), headers: auth(:lisa), as: :json
    assert_response :conflict
    assert_equal "not_waiting", response.parsed_body.dig("error", "code")
    assert_equal "active", asked.reload.status
  end

  test "a stranger, a coach and an unknown id find nothing, and signed out is 401" do
    [ :sarah_koh, :daniel ].each do |name|
      get path, headers: auth(name)
      assert_response :not_found
      assert_equal [ "not_found", "That request isn't one of yours." ], response.parsed_body["error"].values_at("code", "message")
      post path(asked, "take_back"), headers: auth(name), as: :json
      assert_response :not_found
    end
    get "/api/v1/student/weekly_requests/#{SecureRandom.uuid}", headers: auth(:lisa)
    assert_response :not_found
    assert_equal "waiting_for_coach", asked.reload.status

    get path
    assert_response :unauthorized
    post path(asked, "take_back"), as: :json
    assert_response :unauthorized
  end
end
