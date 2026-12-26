require "test_helper"

# The coach's lesson link, booking page and Invite endpoints (slice 3), end to end.
class CoachLessonLinksApiTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def error_code = response.parsed_body.dig("error", "code")
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  def link_body(**overrides)
    { student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student",
      title: "Chloe's serve" }.merge(overrides)
  end

  test "a lesson link is at the price the form showed, or isn't sent, and one more press sends it at the price now" do
    price = lambda do
      get "/api/v1/coach/lesson_links/check", params: link_body.slice(:starts_at, :duration_minutes, :repeats, :place_chosen_by), headers: auth(:daniel)
      response.parsed_body["shown"]
    end
    at_sample_time do
      shown = price.call
      coach.coach_sports.sole.update!(hourly_rate_cents: 12_000)
      assert_no_difference(-> { LessonLink.count }) { post "/api/v1/coach/lesson_links", params: link_body(shown: shown), headers: auth(:daniel), as: :json }
      assert_equal [ 409, "shown_changed", "The price of this lesson has changed, so it isn't sent or booked yet. Check it and press again." ],
                   [ response.status, *response.parsed_body["error"].values_at("code", "message") ]

      post "/api/v1/coach/lesson_links", params: link_body(shown: price.call), headers: auth(:daniel), as: :json
      assert_response :created
      assert_equal 12_000, Lesson.find(response.parsed_body["lesson_id"]).price_cents
    end
  end

  test "the student picker lists the coach's students" do
    at_sample_time { get "/api/v1/coach/students", params: { query: "chl" }, headers: auth(:daniel) }
    assert_response :ok
    student = response.parsed_body["students"].sole
    assert_equal [ "Lisa Moh", "Chloe", "Parent of Chloe", true ], student.values_at("name", "learner_name", "line", "for_child")
  end

  test "a name typed in the student picker goes in the body; an app that still puts it in the address gets the same" do
    at_sample_time { post "/api/v1/coach/students/search", params: { query: "chl" }, headers: auth(:daniel), as: :json }
    assert_response :ok
    typed = response.parsed_body
    assert_equal [ "Chloe" ], typed["students"].pluck("learner_name")
    at_sample_time { get "/api/v1/coach/students", params: { query: "chl" }, headers: auth(:daniel) }
    assert_equal typed, response.parsed_body

    at_sample_time { post "/api/v1/coach/students/search", params: { query: "chl" }, headers: auth(:lisa), as: :json }
    assert_response :forbidden
  end

  test "the student picker can list only who one person books for" do
    at_sample_time { get "/api/v1/coach/students", params: { payer_id: users(:lisa).id }, headers: auth(:daniel) }
    assert_response :ok
    students = response.parsed_body["students"]
    assert_equal [ users(:lisa).id ], students.pluck("payer_id").uniq
    assert_includes students.pluck("learner_name"), "Chloe"

    at_sample_time { get "/api/v1/coach/students", params: { payer_id: SecureRandom.uuid }, headers: auth(:daniel) }
    assert_equal [], response.parsed_body["students"]
  end

  test "checking a time reads Google Calendar again, so a time made busy there a minute ago warns" do
    calendar_connections(:daniel).update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"),
                                          calendars: [ { "id" => "main", "name" => "Daniel" } ], blocking_ids: [ "main" ])
    with_google_calendar do |google|
      google.busy_times = { "main" => [ GoogleCalendar::Span.new(starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00")) ] }
      at_sample_time do
        get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60 }, headers: auth(:daniel)
      end
    end
    assert_response :ok
    assert_equal [ "Your Google Calendar is busy then." ], response.parsed_body["warnings"]
  end

  test "New lesson starts at the coach's next free time, not inside a day off or holiday" do
    travel_to(t("2026-12-11 09:00")) do
      get "/api/v1/coach/lesson_links/next_free", params: { duration_minutes: 60 }, headers: auth(:daniel)
    end
    assert_response :ok
    assert_equal({ "starts_at" => "2026-12-12T07:00:00+08:00" }, response.parsed_body)

    travel_to(t("2026-12-24 08:00")) { get "/api/v1/coach/lesson_links/next_free", headers: auth(:daniel) }
    assert_equal "2026-12-28T07:00:00+08:00", response.parsed_body["starts_at"]

    coach.weekly_availabilities.delete_all
    travel_to(t("2026-12-11 09:00")) { get "/api/v1/coach/lesson_links/next_free", headers: auth(:daniel) }
    assert_equal({ "starts_at" => nil }, response.parsed_body)
  end

  test "checking a time answers the price, and a bad length is refused" do
    at_sample_time do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60 }, headers: auth(:daniel)
    end
    assert_response :ok
    assert_equal({ "refusal" => nil, "warnings" => [], "price" => "S$80", "price_line" => "No distance charge.", "price_line_opens" => nil,
                   "hourly_rate_cents" => 8000, "usual_hourly_rate_cents" => 8000, "ends_on" => nil, "shown" => "8000", "confirm" => nil },
                 response.parsed_body)

    at_sample_time do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 45 }, headers: auth(:daniel)
    end
    assert_response :unprocessable_entity
    assert_equal "link_length", error_code
  end

  test "a link can have its own rate: the check prices it, and the lesson or series keeps it" do
    at_sample_time do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, hourly_rate_cents: 6000 },
                                              headers: auth(:daniel)
    end
    assert_response :ok
    assert_equal [ "S$90", 6000, 8000 ], response.parsed_body.values_at("price", "hourly_rate_cents", "usual_hourly_rate_cents")

    at_sample_time do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, hourly_rate_cents: 50 },
                                              headers: auth(:daniel)
    end
    assert_response :unprocessable_entity
    assert_equal [ "link_rate", "Set a rate from S$1.04 to S$1,000 an hour." ], [ error_code, response.parsed_body.dig("error", "message") ]

    at_sample_time { post "/api/v1/coach/lesson_links", params: link_body(hourly_rate_cents: 6000), headers: auth(:daniel), as: :json }
    assert_response :created
    assert_equal 6000, Lesson.find(response.parsed_body["lesson_id"]).rate_cents

    at_sample_time do
      post "/api/v1/coach/lesson_links", params: link_body(starts_at: "2026-12-17T08:00:00+08:00", repeats: true, hourly_rate_cents: 7050),
                                         headers: auth(:daniel), as: :json
    end
    assert_response :created
    lesson = Lesson.find(response.parsed_body["lesson_id"])
    assert_equal [ 7050, 7050 ], [ lesson.rate_cents, lesson.recurring_series.rate_cents ]
    assert_equal 8000, CoachSport.find_by!(coach_profile: coach, sport: sports(:tennis)).hourly_rate_cents
  end

  test "sending a link answers 201 with what to share, and the lesson details show it waiting" do
    at_sample_time { post "/api/v1/coach/lesson_links", params: link_body, headers: auth(:daniel), as: :json }
    assert_response :created
    link = response.parsed_body["link"]
    assert_match %r{\Ahttps://hicoach\.app/l/[0-9A-Z]{5}-[0-9A-Z]{5}\z}, link["url"]
    assert_equal "Chloe's serve with Daniel Reyes", link["heading"]
    assert link["message"].start_with?("Hi Lisa, here's Chloe's next lesson with me: Wed 16 Dec, 8:00 am at Condo court, East Coast.")

    at_sample_time { get "/api/v1/coach/lessons/#{response.parsed_body['lesson_id']}", headers: auth(:daniel) }
    assert_response :ok
    body = response.parsed_body
    assert_equal "waiting_for_student", body.dig("lesson", "status")
    assert_equal "Waiting for Lisa Moh to accept", body.dig("link", "waiting_line")
    assert_equal link["code"], body.dig("link", "code")
    assert_equal [ "this_lesson" ], body.dig("edit", "scopes")
  end

  test "a link for a time a confirmed lesson takes is refused with 409" do
    at_sample_time do
      post "/api/v1/coach/lesson_links", params: link_body(starts_at: lessons(:chloe_today).starts_at.iso8601), headers: auth(:daniel), as: :json
    end
    assert_response :conflict
    assert_equal "time_taken", error_code
  end

  test "editing a lesson's details answers the details as they now stand" do
    at_sample_time do
      patch "/api/v1/coach/lessons/#{lessons(:chloe_today).id}", params: { title: "Chloe's volleys" }, headers: auth(:daniel), as: :json
    end
    assert_response :ok
    assert_equal "Chloe's volleys", response.parsed_body["title"]

    at_sample_time do
      patch "/api/v1/coach/lessons/#{lessons(:chloe_today).id}", params: { scope: "every_lesson" }, headers: auth(:daniel), as: :json
    end
    assert_response :unprocessable_entity
    assert_equal "invalid_scope", error_code
  end

  test "another coach's lesson can't be edited" do
    at_sample_time do
      patch "/api/v1/coach/lessons/#{lessons(:mei_nina_confirmed).id}", params: { title: "x" }, headers: auth(:daniel), as: :json
    end
    assert_response :not_found
  end

  test "the booking page address can be read and changed" do
    at_sample_time { get "/api/v1/coach/booking_page", headers: auth(:daniel) }
    assert_response :ok
    old_slug = response.parsed_body["slug"]

    at_sample_time { patch "/api/v1/coach/booking_page", params: { slug: "coach-daniel" }, headers: auth(:daniel), as: :json }
    assert_response :ok
    assert_equal "hicoach.app/coach-daniel", response.parsed_body["shown"]
    assert CoachProfileOldSlug.exists?(slug: old_slug)

    at_sample_time { patch "/api/v1/coach/booking_page", params: { slug: "admin" }, headers: auth(:daniel), as: :json }
    assert_response :unprocessable_entity
    assert_equal "address_format", error_code
  end

  test "the Invite list: add, mark sent, remove" do
    at_sample_time { post "/api/v1/coach/invited_students", params: { name: "Marcus Tan", mobile: "9123 4567" }, headers: auth(:daniel), as: :json }
    assert_response :created
    student = response.parsed_body["students"].sole
    assert_equal [ "+6591234567", false ], student.values_at("mobile", "sent")
    assert student["whatsapp_url"].start_with?("https://wa.me/6591234567?text=Hi%20Marcus")

    at_sample_time { post "/api/v1/coach/invited_students/#{student['id']}/sent", headers: auth(:daniel) }
    assert_response :ok
    assert_equal 1, response.parsed_body["sent_count"]

    at_sample_time { delete "/api/v1/coach/invited_students/#{student['id']}", headers: auth(:daniel) }
    assert_response :no_content
    at_sample_time { delete "/api/v1/coach/invited_students/#{student['id']}", headers: auth(:daniel) }
    assert_response :not_found
    assert_equal "invite_not_found", error_code

    at_sample_time { post "/api/v1/coach/invited_students", params: { name: "Ann", mobile: "123" }, headers: auth(:daniel), as: :json }
    assert_response :unprocessable_entity
    assert_equal "invite_mobile", error_code
  end
end
