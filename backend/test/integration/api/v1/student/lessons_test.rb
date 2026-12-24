require "test_helper"

# The app's student Home, Lessons, History and lesson page (spec, "Student screens in the phone app").
# Sat 12 Dec 2026, 8:45 am. Lisa pays for her daughter Chloe's Saturday lessons with Daniel: today at 11:00
# am, Sat 19 Dec and Sat 2 Jan, each with 1 h of credit. Sat 26 Dec is skipped for Daniel's holiday.
class StudentLessonsApiTest < ActionDispatch::IntegrationTest
  include ExampleMatching

  setup { travel_to t("2026-12-12 08:45") }

  def daniel = coach_profiles(:daniel)
  def today = lessons(:chloe_today)
  def dec_19 = lessons(:chloe_dec_19)

  # Most of the sample students have no password.
  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def ask(path, user = :lisa)
    get "/api/v1/student/#{path}", headers: auth(user)
    assert_response :ok
    response.parsed_body
  end

  def daniel_asks_to_move(lesson, **attributes)
    RescheduleRequest.create!({ lesson: lesson, requested_by: users(:daniel), scope: "this_lesson",
                                new_starts_at: t("2026-12-14 17:00"), new_ends_at: t("2026-12-14 18:00") }.merge(attributes))
  end

  def daniel_sends_a_lesson
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: daniel, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id }, starts_at: "2026-12-22T18:00:00+08:00",
      duration_minutes: 60, repeats: false, place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student"
    )
    LessonLinks::Create.new(daniel, params, now: Time.current).call
  end

  # Lisa's own lesson, which Daniel hasn't answered.
  def lisa_asks(**attributes)
    lisa = Learner.find_by(user: users(:lisa)) || Learner.create!(name: "Lisa Moh", user: users(:lisa))
    Lesson.create!({ coach_profile: daniel, sport: sports(:tennis), learner: lisa, payer: users(:lisa), status: "waiting_for_coach",
                     created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24,
                     starts_at: t("2026-12-16 19:30"), ends_at: t("2026-12-16 20:30") }.merge(attributes))
  end

  test "Home has Lisa's next lesson, what waits for her and for Daniel, and her coach" do
    daniel_asks_to_move(dec_19)
    link = daniel_sends_a_lesson
    asked = lisa_asks
    give_credit(users(:lisa), 180, expires_on: Date.new(2027, 10, 1))
    home = ask("home")

    assert_matches_example "student_home.json", home
    assert_equal [ "Lisa", "Sat 12 Dec", nil ], home.values_at("first_name", "today", "find_coach")
    assert_equal({ "kind" => "lesson", "id" => today.id, "state" => "booked", "starts_at" => "2026-12-12T11:00:00+08:00",
                   "day" => "Today", "time" => "11:00 am", "length" => "1 h", "title" => "Chloe's backhand with Daniel",
                   "who" => "Chloe", "place" => "Condo court, East Coast", "line" => nil, "status" => nil }, home["next_lesson"])
    assert_equal [ [ "lesson", dec_19.id, "Sat 19 Dec", "Move to Mon 14 Dec, 5:00 pm?" ],
                   [ "lesson_link", link.display_code, "Tue 22 Dec", "Accept this lesson?" ] ],
                 home["waiting_for_you"].map { _1.values_at("kind", "id", "day", "line") }
    waiting = home["waiting_for_coach"].sole
    assert_equal [ asked.id, "Tennis with Daniel", "Lisa", "7:30 pm", nil, "Waiting for Daniel" ],
                 waiting.values_at("id", "title", "who", "time", "line", "status")
    assert_equal [ [ "booked", "Sat 2 Jan" ] ], home["coming_up"].map { _1.values_at("state", "day") }, "not the one Daniel asked to move"
    coach = home["coaches"].sole
    assert_equal [ "daniel-reyes", "Daniel Reyes", "Daniel", [ "3 h of credit until 1 Oct 2027" ] ],
                 coach.values_at("slug", "name", "first_name", "credit_lines")
  end

  test "Home lists the first three lessons after the next one" do
    [ "2026-12-14 17:00", "2026-12-15 17:00", "2026-12-16 17:00" ].each do |at|
      create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t(at), ends_at: t(at) + 1.hour)
    end
    home = ask("home")
    assert_equal today.id, home["next_lesson"]["id"]
    assert_equal [ "Mon 14 Dec", "Tue 15 Dec", "Wed 16 Dec" ], home["coming_up"].map { _1["day"] }
  end

  test "Lessons lists everything to come once, by date, with what is asked, skipped or waited for" do
    daniel_asks_to_move(dec_19)
    daniel_sends_a_lesson
    lisa_asks
    body = ask("lessons")

    assert_matches_example "student_lessons.json", body
    assert_equal [ [ "Today", "booked", "1 h", nil ],
                   [ "Wed 16 Dec", "waiting_for_coach", "1 h", nil ],
                   [ "Sat 19 Dec", "waiting_for_you", "1 h", "Move to Mon 14 Dec, 5:00 pm?" ],
                   [ "Tue 22 Dec", "waiting_for_you", "1 h", "Accept this lesson?" ],
                   [ "Sat 26 Dec", "skipped", "No lesson", "Pick another time by Sat 23 Jan." ],
                   [ "Sat 2 Jan", "booked", "1 h", nil ] ],
                 body["lessons"].map { _1.values_at("day", "state", "length", "line") }
  end

  test "a lesson Daniel asks to move is listed even more than 4 weeks ahead" do
    far = create_confirmed(learner: :marcus, starts_at: t("2027-02-06 11:00"), ends_at: t("2027-02-06 12:00"))
    assert_not_includes ask("lessons", :marcus)["lessons"].map { _1["id"] }, far.id
    daniel_asks_to_move(far, new_starts_at: t("2027-02-07 11:00"), new_ends_at: t("2027-02-07 12:00"))
    assert_equal 1, ask("lessons", :marcus)["lessons"].count { _1["id"] == far.id }
  end

  test "the line says what a move or a booking is really asking for" do
    request = daniel_asks_to_move(dec_19, scope: "all_later", new_starts_at: t("2026-12-20 07:00"), new_ends_at: t("2026-12-20 08:00"))
    line = -> { ask("home")["waiting_for_you"].sole["line"] }
    assert_equal "Move to Sun 20 Dec, 7:00 am, with every later lesson?", line.call
    request.update!(scope: "until", until_on: Date.new(2027, 1, 2))
    assert_equal "Move to Sun 20 Dec, 7:00 am, with the lessons up to Sat 2 Jan?", line.call
    request.update!(scope: "this_lesson", until_on: nil)
    [ "2026-12-20 07:00", "2026-12-21 07:00" ].each { request.reschedule_request_times.create!(starts_at: t(_1), ends_at: t(_1) + 1.hour) }
    assert_equal "Move to one of 2 new times?", line.call

    assert_equal "Asked to move to Sun 13 Dec, 7:00 am.", ask("home", :alex)["waiting_for_coach"].find { _1["line"]&.start_with?("Asked") }["line"]
    weekly = ask("home", :sarah_koh)["waiting_for_coach"].sole
    assert_equal [ "weekly_request", recurring_series(:sarah_koh_wednesdays).id, "Wed 16 Dec", "Every Wednesday." ],
                 weekly.values_at("kind", "id", "day", "line")
  end

  test "a lesson Daniel disagrees about waits for Lisa's side" do
    ended = create_confirmed(learner: :marcus, starts_at: t("2026-12-11 09:00"), ends_at: t("2026-12-11 10:00"), status: "completed")
    Disagreement.create!(lesson: ended, side: "coach", opened_by: users(:daniel), opened_at: Time.current, reason: "The lesson went ahead.")
    card = ask("home", :marcus)["waiting_for_you"].sole
    assert_equal [ ended.id, "Daniel disagrees. Send your side." ], card.values_at("id", "line")
  end

  test "a group class shows with its place, and a full one shows the waiting list" do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    GroupClassPlace.create!(group_class: group_class, learner: learners(:priya), payer: users(:priya), status: "confirmed")
    GroupClassWait.create!(group_class: group_class, learner: learners(:chloe), payer: users(:lisa))

    place = ask("lessons", :priya)["lessons"].find { _1["kind"] == "group_class" }
    assert_equal [ group_class.id, "booked", "1 h 30 min", "Beginners' clinic with Daniel", "Priya", "Kallang Tennis Centre" ],
                 place.values_at("id", "state", "length", "title", "who", "place")
    wait = ask("lessons")["lessons"].find { _1["kind"] == "group_class" }
    assert_equal [ "waiting_list", "Chloe", "Full. Chloe is on the waiting list." ], wait.values_at("state", "who", "line")

    # She asked to be told: once a place is open the card says so, as the class's page does.
    GroupClassWait.sole.update!(way: "tell")
    GroupClassPlace.sole.update!(status: "cancelled", cancelled_at: Time.current)
    wait = ask("lessons")["lessons"].find { _1["kind"] == "group_class" }
    assert_equal "There's a place now. Open the class to take it.", wait["line"]
  end

  test "someone new has an empty Home and Lessons" do
    wei_ling = User.create!(email: "wei.ling@example.sg", name: "Wei Ling Tan", roles: [ "student" ], password: "correct-horse")
    post "/api/v1/sessions", params: { email: "wei.ling@example.sg", password: "correct-horse" }, as: :json
    headers = bearer(response.parsed_body.fetch("token"))
    get "/api/v1/student/home", headers: headers
    assert_equal [ nil, [], [], [] ], response.parsed_body.values_at("next_lesson", "waiting_for_you", "waiting_for_coach", "coaches")
    assert_equal({ "title" => "No lessons yet", "line" => "Find a coach, or open your coach's link.", "button" => "Find a coach" },
                 response.parsed_body["find_coach"], "nobody invited Wei Ling: Home offers Find a coach")
    # A chat alone isn't having a coach (Student::HasCoach, tested way by way): Home is still empty, so the button stays.
    Conversation.create!(coach_profile: coach_profiles(:daniel), person: wei_ling)
    get "/api/v1/student/home", headers: headers
    assert_equal [ [], "No lessons yet" ], [ response.parsed_body["coaches"], response.parsed_body.dig("find_coach", "title") ]
    coach_profiles(:daniel).user.update!(closed_at: Time.current)
    get "/api/v1/student/home", headers: headers
    assert_equal({ "title" => "Daniel is no longer on HiCoach", "line" => "Find a coach, or open another coach's link.", "button" => "Find a coach" },
                 response.parsed_body["find_coach"], "Wei Ling's only coach closed their account")
    get "/api/v1/student/lessons", headers: headers
    assert_empty response.parsed_body["lessons"]
    get "/api/v1/student/lessons/history", headers: headers
    assert_equal({ "months" => [], "next_page" => nil }, response.parsed_body)
  end

  test "History has the lessons that ended under their month, 20 to a page" do
    today.update_columns(status: "completed")
    travel_to t("2026-12-12 12:30")
    body = ask("lessons/history")
    assert_matches_example "student_history.json", body
    december = body["months"].first
    assert_equal "December", december["name"]
    assert_equal({ "id" => today.id, "class_id" => nil, "when" => "Sat 12 Dec, 11:00 am", "title" => "Chloe's backhand with Daniel", "who" => "Chloe",
                   "cost" => "1 credit used" }, december["lessons"].first)

    21.times { |n| create_confirmed(learner: :james_wu, starts_at: t("2025-09-01 10:00") + n.days, ends_at: t("2025-09-01 11:00") + n.days, status: "completed") }
    get "/api/v1/student/lessons/history", params: { page: 2 }, headers: auth(:james_wu)
    assert_equal [ "September 2025", nil ], [ response.parsed_body["months"].last["name"], response.parsed_body["next_page"] ]
    assert_equal 2, ask("lessons/history", :james_wu)["next_page"]
  end

  test "a lesson's page says what it is, how it is paid and the notes, and nothing twice" do
    body = ask("lessons/#{today.id}")
    assert_matches_example "student_lesson.json", body
    assert_equal [ "Booked", true, "Today, 11:00 am", "Chloe's backhand with Daniel", "Chloe, 1 h" ],
                 body.values_at("status", "booked", "when", "title", "who")
    assert_equal [ [ "Repeats", "Every Saturday" ], [ "Place", "Condo court, East Coast" ], [ "Court", "You book it" ], [ "Price", "1 h of credit" ] ],
                 body["rows"].map { _1.values_at("label", "value") }
    assert_equal [ [ "From Daniel", "Two-handed backhand today. Bring water." ], [ "From you", "Chloe has school team trials in January." ] ],
                 body["notes"].map { _1.values_at("label", "text") }
    assert_not_includes response.body, "tell the guard", "Daniel's private note"
  end

  test "a lesson shows the coach's note from the previous lesson until it has its own, and never the private note" do
    today.update!(coach_private_note: "Only for Daniel.")
    notes = ->(user = :lisa) { ask("lessons/#{dec_19.id}", user)["notes"].map { _1.values_at("label", "text") } }
    before = [ [ "From Daniel · previous lesson, Sat 12 Dec", "Two-handed backhand today. Bring water." ] ]
    assert_equal before, notes.call
    assert_not_includes response.body, "Only for Daniel."
    # The private note alone was written on the lesson before: there is nothing for the student from it.
    today.update!(coach_note_for_student: nil)
    assert_empty notes.call

    today.update!(coach_note_for_student: "Two-handed backhand today. Bring water.")
    dec_19.update!(coach_note_for_student: "Serve today.")
    assert_equal [ [ "From Daniel", "Serve today." ] ], notes.call
    # Emptied by the coach, it stays empty.
    dec_19.update!(coach_note_for_student: "")
    assert_empty notes.call
  end

  test "the previous lesson's note is only for someone who can open that lesson" do
    before = "From Daniel · previous lesson, Sat 12 Dec"
    label = ->(headers) { get "/api/v1/student/lessons/#{dec_19.id}", headers: headers; response.parsed_body["notes"].map { _1["label"] } }
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), users(:alex), now: Time.current)
    assert_equal [ before ], label.call(auth(:alex)), "Chloe's other parent opens both lessons"

    # Alex pays for this lesson and is no longer her parent: the lesson before is Lisa's.
    GuardianLink.where(parent: users(:alex)).delete_all
    dec_19.update_columns(payer_id: users(:alex).id)
    assert_empty label.call(auth(:alex))
    assert_not_includes response.body, "Two-handed backhand"
    assert_equal [ before ], label.call(auth(:lisa))
  end

  test "the price is what credit doesn't cover, and a place picked on the map opens it" do
    place = Place.create!(google_place_id: "kallang-1", address: "52 Stadium Road, Singapore")
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"),
                              location_name: "Kallang Tennis Centre", place: place)
    row = ->(label) { ask("lessons/#{lesson.id}", :sarah_koh)["rows"].find { _1["label"] == label } }
    assert_equal "S$80", row.call("Price")["value"]
    assert_includes row.call("Place")["maps_url"], "query_place_id=kallang-1"
    lesson.update_column(:reserved_credit_minutes, 30)
    assert_equal "30 min of credit, S$40", row.call("Price")["value"]
    lesson.update!(location_name: nil, place: nil)
    assert_equal({ "label" => "Place", "value" => "Agree with Daniel", "maps_url" => nil }, row.call("Place"))
  end

  test "a past lesson says what was paid, and a cancelled one has no price" do
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    with_payments do
      give_card(users(:sarah_koh))
      Payments::PlaceHold.new(lesson, now: Time.current).call
      travel_to t("2026-12-15 11:01")
      CardChargesJob.perform_now
      rows = ask("lessons/#{lesson.id}", :sarah_koh)["rows"].to_h { _1.values_at("label", "value") }
      assert_equal [ nil, "S$80 charged to your card" ], rows.values_at("Price", "Payment")
      # No place was ever agreed, and there is nothing left to agree. One that was is still said.
      assert_not rows.key?("Place")
      lesson.update!(location_name: "Kallang Tennis Centre")
      assert_includes ask("lessons/#{lesson.id}", :sarah_koh)["rows"], { "label" => "Place", "value" => "Kallang Tennis Centre", "maps_url" => nil }
    end

    travel_to t("2026-12-15 11:30")
    free = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-29 10:00"), ends_at: t("2026-12-29 11:00"))
    Lessons::CancelByStudent.new(users(:sarah_koh), free, scope: "this_lesson", note: nil, now: Time.current).call
    body = ask("lessons/#{free.id}", :sarah_koh)
    assert_equal [ "Cancelled", [ "You cancelled this lesson on Tue 15 Dec. Nothing is charged." ] ], body.values_at("status", "lines")
    assert_empty body["rows"].select { %w[Price Payment].include?(_1["label"]) }
  end

  test "a booking offering several times lists them" do
    lesson = lisa_asks
    [ "2026-12-16 19:30", "2026-12-17 19:30" ].each { lesson.booking_times.create!(starts_at: t(_1), ends_at: t(_1) + 1.hour) }
    assert_equal "1 other time offered.", ask("home")["waiting_for_coach"].sole["line"]
    body = ask("lessons/#{lesson.id}")
    assert_equal [ "Waiting for Daniel", "2 times offered" ], body.values_at("status", "when")
    assert_includes body["rows"].map { _1.values_at("label", "value") }, [ "Times", "Wed 16 Dec, 7:30 pm; Thu 17 Dec, 7:30 pm" ]
  end

  test "a booking that asks for a group class says what each student pays, and isn't found once it is one" do
    lesson = lisa_asks(class_rates: { "1" => 8000, "2" => 6000 })
    rows = ask("lessons/#{lesson.id}")["rows"].to_h { _1.values_at("label", "value") }
    assert_equal [ "Up to 2 students. You get a link to send your friends once Daniel accepts.",
                   "Each student pays S$80 with 1 in the class or S$60 with 2.", nil ], rows.values_at("Class", "Price", "Distance charge")

    lesson.update_column(:status, "class_made")
    get "/api/v1/student/lessons/#{lesson.id}", headers: auth(:lisa)
    assert_response :not_found
    assert_empty ask("home")["waiting_for_coach"]
  end

  test "Tom sees Chloe's lesson that Lisa booked, and who pays" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    headers = bearer(response.parsed_body.fetch("token"))

    get "/api/v1/student/home", headers: headers
    assert_equal today.id, response.parsed_body.dig("next_lesson", "id")
    get "/api/v1/student/lessons/#{today.id}", headers: headers
    assert_includes response.parsed_body["rows"].map { _1.values_at("label", "value") }, [ "Paid by", "Lisa Moh" ]
    assert_includes response.parsed_body["rows"].map { _1.values_at("label", "value") }, [ "Court", "Lisa books it" ]
    assert_includes response.parsed_body["notes"].map { _1["label"] }, "From Lisa"
  end

  test "a stranger and the coach don't find Lisa's lesson, and their lists don't have it" do
    %i[marcus daniel].each do |user|
      headers = auth(user)
      [ today.id, SecureRandom.uuid, "nonsense" ].each do |id|
        get "/api/v1/student/lessons/#{id}", headers: headers
        assert_response :not_found
        assert_equal [ "not_found", "That lesson isn't one of yours." ], response.parsed_body["error"].values_at("code", "message")
      end
      get "/api/v1/student/lessons", headers: headers
      assert_not_includes response.body, today.id
    end
  end

  test "every address needs a sign-in" do
    [ "home", "lessons", "lessons/history", "lessons/#{today.id}" ].each do |path|
      get "/api/v1/student/#{path}"
      assert_response :unauthorized, path
    end
  end
end
