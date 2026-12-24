require "test_helper"

class CoachStudentPageApiTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def chloe = learners(:chloe)
  def now = t("2026-12-12 08:45")

  setup do
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: chloe, joined_on: Date.new(2026, 9, 1))
  end

  def call(method, path, user: :daniel, params: nil)
    travel_to(now) { send(method, path, headers: auth(user), params: params, as: (:json if params)) }
    response.parsed_body
  end

  def page(learner = chloe, user: :daniel) = call(:get, "/api/v1/coach/students/#{learner.id}", user: user)

  def taught(learner, starts_at)
    Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learner, payer: users(:lisa), starts_at: t(starts_at),
                   ends_at: t(starts_at) + 1.hour, status: "completed", created_via: "student_booking", rate_cents: 8000,
                   cancellation_window_hours: 24, reserved_credit_minutes: 0, location_name: "Bishan court 2")
  end

  test "GET /api/v1/coach/students/:id matches docs/api/examples/coach_student.json" do
    taught(chloe, "2026-12-08 16:00")
    StudentNote.create!(coach_profile: coach, learner: chloe, body: "Backhand is getting stronger.")
    body = page
    assert_response :ok
    assert_matches_example "coach_student.json", body
    overview = call(:get, "/api/v1/coach/students/overview")
    assert_equal overview["students"].find { _1["learner_id"] == chloe.id }, body["student"]
    assert_equal "Backhand is getting stronger.", body["note"]["text"]
    assert_equal [ lessons(:chloe_today).id ], body["coming_up"].map { _1["id"] }.first(1)
    assert body["coming_up"].all? { _1["learner_name"] == "Chloe" }
    # The sample data has finished lessons of Chloe's of its own; the one made here is the latest.
    assert_equal "Taught", body["history"]["lessons"].first["outcome"]
    assert_nil body["history"]["next_page"]
  end

  test "a page of history" do
    21.times { |i| taught(chloe, format("2026-11-%02d 09:00", i + 1)) }
    finished = Lesson.where(coach_profile: coach, learner: chloe, status: %w[completed cancelled declined]).count
    first = page["history"]
    assert_equal [ 20, 2 ], [ first["lessons"].size, first["next_page"] ]
    more = call(:get, "/api/v1/coach/students/#{chloe.id}/history?page=2")
    assert_response :ok
    assert_equal [ finished - 20, nil ], [ more["lessons"].size, more["next_page"] ]
    assert_empty first["lessons"].map { _1["id"] } & more["lessons"].map { _1["id"] }
  end

  test "each child's page has only their own lessons and note" do
    ethan = Learner.create!(name: "Ethan", birth_year: 2019)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: ethan, joined_on: Date.new(2026, 9, 1))
    ethans = taught(ethan, "2026-12-08 16:00")
    call(:put, "/api/v1/coach/students/#{ethan.id}/note", params: { text: "Ethan's note" })
    body = page(ethan)
    assert_equal [ [], 1, "Ethan's note" ], [ body["coming_up"], body["history"]["lessons"].size, body["note"]["text"] ]
    chloes = page
    assert_nil chloes["note"]
    assert_not_includes chloes["history"]["lessons"].map { _1["id"] }, ethans.id
  end

  test "the note is saved, shown and removed" do
    saved = call(:put, "/api/v1/coach/students/#{chloe.id}/note", params: { text: "  Wants the junior league.  " })
    assert_response :ok
    assert_equal({ "text" => "Wants the junior league.", "saved_on" => "Sat 12 Dec" }, saved["note"])
    assert_equal saved["note"], page["note"]
    call(:put, "/api/v1/coach/students/#{chloe.id}/note", params: { text: "Changed" })
    assert_equal "Changed", page["note"]["text"]
    assert_equal 1, StudentNote.where(learner: chloe).count
    assert_equal({ "note" => nil }, call(:put, "/api/v1/coach/students/#{chloe.id}/note", params: { text: " " }))
    assert_nil page["note"]
  end

  test "an older phone's save doesn't replace a note written since: it is refused, with the note there is" do
    save = ->(text, shown) { call(:put, "/api/v1/coach/students/#{chloe.id}/note", params: { text: text, shown: shown }) }
    save.call("Serve first.", "")
    save.call("Serve first. Then volleys.", "Serve first.")
    assert_response :ok

    refused = save.call("Bring a hat.", "Serve first.")
    assert_response :conflict
    assert_equal({ "code" => "note_changed", "message" => "Nothing was done: you changed this on another phone or computer, after you opened it.",
                   "note" => { "text" => "Serve first. Then volleys.", "saved_on" => "Sat 12 Dec" } }, refused["error"])
    assert_equal "Serve first. Then volleys.", page["note"]["text"]
    # The same save again, its answer lost, isn't a change by somebody.
    save.call("Serve first. Then volleys.", "Serve first.")
    assert_response :ok
    # Seen by now, it can be replaced; and one removed since says there is none.
    save.call("", "Serve first. Then volleys.")
    assert_response :ok
    assert_nil save.call("Bring a hat.", "Serve first. Then volleys.").dig("error", "note")
    assert_response :conflict
    assert_nil page["note"]
  end

  test "a note over 2,000 characters is refused" do
    body = call(:put, "/api/v1/coach/students/#{chloe.id}/note", params: { text: "a" * 2001 })
    assert_response :unprocessable_entity
    assert_equal "note_too_long", body.dig("error", "code")
    assert_not StudentNote.exists?
  end

  test "another coach can't see or change the page, and never sees the note" do
    StudentNote.create!(coach_profile: coach, learner: chloe, body: "Daniel's own")
    page(user: :other_coach)
    assert_response :not_found
    call(:get, "/api/v1/coach/students/#{chloe.id}/history", user: :other_coach)
    assert_response :not_found
    call(:put, "/api/v1/coach/students/#{chloe.id}/note", user: :other_coach, params: { text: "Mine now" })
    assert_response :not_found
    assert_equal [ "Daniel's own" ], StudentNote.pluck(:body)
  end

  test "someone who is not the coach's student, or no learner at all, is not found" do
    page(learners(:nina))
    assert_response :not_found
    assert_equal "That student hasn't booked with you.", response.parsed_body.dig("error", "message")
    call(:get, "/api/v1/coach/students/no-such-learner")
    assert_response :not_found
  end

  test "the page is for coaches only" do
    get "/api/v1/coach/students/#{chloe.id}"
    assert_response :unauthorized
    page(user: :lisa)
    assert_response :forbidden
  end

  test "a note saved in another year says the year" do
    StudentNote.create!(coach_profile: coach, learner: chloe, body: "Old note", updated_at: t("2025-12-10 10:00"))
    assert_equal "Wed 10 Dec 2025", page["note"]["saved_on"]
  end

  test "a note request with no text is refused and keeps the note" do
    StudentNote.create!(coach_profile: coach, learner: chloe, body: "Keep me")
    call(:put, "/api/v1/coach/students/#{chloe.id}/note", params: { note: "wrong name" })
    assert_response :bad_request
    assert_equal [ "Keep me" ], StudentNote.pluck(:body)
  end

  test "a confirmed lesson under way is still coming up until it ends" do
    ethan = Learner.create!(name: "Ethan", birth_year: 2019)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: ethan, joined_on: Date.new(2026, 9, 1))
    lesson = taught(ethan, "2026-12-12 08:15")
    lesson.update_columns(status: "confirmed")
    assert_equal [ lesson.id ], page(ethan)["coming_up"].map { _1["id"] }
    lesson.update_columns(ends_at: now)
    assert_empty page(ethan)["coming_up"]
    lesson.update_columns(status: "waiting_for_student", ends_at: now + 30.minutes)
    assert_empty page(ethan)["coming_up"]
  end

  test "a group class they are in is coming up until it ends, then in the history, and opens as a class" do
    ethan = Learner.create!(name: "Ethan", birth_year: 2019)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: ethan, joined_on: Date.new(2026, 9, 1))
    group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), title: "Beginners' clinic", starts_at: now - 30.minutes, ends_at: now + 30.minutes,
                                     capacity: 4, min_students: 2, location_name: "Kallang Tennis Centre", cancellation_window_hours: 24,
                                     rates: [ 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 6000 } })
    GroupClassPlace.create!(group_class: group_class, learner: ethan, payer: users(:lisa), status: "confirmed")
    body = page(ethan)
    assert_equal [ [ group_class.id, "1 of 4 joined" ] ], body["coming_up_classes"].map { _1.values_at("id", "joined_line") }
    assert_equal [ [], 0 ], [ body["history"]["lessons"], body["student"]["lessons_taught"] ]

    group_class.update_columns(ends_at: now)
    body = page(ethan)
    assert_empty body["coming_up_classes"]
    assert_equal [ [ group_class.id, "Beginners' clinic" ] ], body["history"]["lessons"].map { _1.values_at("id", "class_title") }
    assert_equal 1, body["student"]["lessons_taught"]
  end
end
