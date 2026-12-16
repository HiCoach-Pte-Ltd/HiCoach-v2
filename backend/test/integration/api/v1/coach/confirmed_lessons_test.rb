require "test_helper"

# The coach books a lesson as confirmed, paid with the student's credit (spec, "Lessons the coach
# confirms", 11 Dec 2026): POST /api/v1/coach/lessons, and `confirm` on New lesson's check.
class CoachConfirmedLessonsApiTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def error_code = response.parsed_body.dig("error", "code")
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def booked = Lesson.where(created_via: "coach_confirmed")

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    CreditBatch.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 120,
                        added_at: t("2026-12-01 10:00"), expires_on: Date.new(2030, 1, 1))
  end

  def body(**overrides)
    { student: { learner_id: learners(:chloe).id, payer_id: lisa.id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student" }.merge(overrides)
  end

  def book(as: :daniel, **overrides)
    at_sample_time { post "/api/v1/coach/lessons", params: body(**overrides), headers: auth(as), as: :json }
  end

  test "the lesson is booked, and the answer says what the student was told" do
    book
    assert_response :created
    lesson = booked.sole
    assert_equal({ "lesson_id" => lesson.id,
                   "notice" => "Chloe's lesson on Wed 16 Dec, 8:00 am is booked. Lisa has been told and can cancel free until Tue 15 Dec, 8:00 am." },
                 response.parsed_body)
    assert_equal [ "confirmed", 60 ], [ lesson.status, lesson.reserved_credit_minutes ]

    at_sample_time { get "/api/v1/coach/lessons/#{lesson.id}", headers: auth(:daniel) }
    assert_response :ok
  end

  test "sent twice it answers with the same lesson and reserves the credit once" do
    book
    first = response.parsed_body
    book
    assert_response :ok
    assert_equal first, response.parsed_body
    assert_equal [ 1, 60 ], [ booked.count, CreditUse.sum(:minutes) ]
  end

  test "refusals come back with their code and sentence, and nothing is booked" do
    book(duration_minutes: 180)
    assert_response :conflict
    assert_equal [ "confirm_credit", "Lisa has 2 h of tennis credit left, which doesn't cover this lesson. Send it as a lesson link." ],
                 response.parsed_body["error"].values_at("code", "message")
    book(starts_at: "2026-12-13T08:30:00+08:00", duration_minutes: 30)
    assert_equal "confirm_notice", error_code
    book(starts_at: "2026-12-12T09:00:00+08:00")
    assert_equal "confirm_notice", error_code
    book(duration_minutes: 45)
    assert_response :unprocessable_entity
    assert_equal 0, booked.count
  end

  test "another coach can't book for a student who isn't theirs, a student can't book at all, and nobody signed out" do
    CoachSport.create!(coach_profile: coach_profiles(:mei), sport: sports(:tennis), hourly_rate_cents: 9000)
    book(as: :other_coach)
    assert_equal [ 422, "link_student" ], [ response.status, error_code ]
    book(as: :lisa)
    assert_response :forbidden
    at_sample_time { post "/api/v1/coach/lessons", params: body, as: :json }
    assert_response :unauthorized
    assert_equal 0, booked.count
  end

  test "a coach whose account is switched off books nothing" do
    token = auth(:daniel)
    users(:daniel).update_columns(switched_off_at: Time.current)
    at_sample_time { post "/api/v1/coach/lessons", params: body, headers: token, as: :json }
    assert_response :unauthorized
    assert_equal 0, booked.count
  end

  test "New lesson's check says whether the student picked can be booked as confirmed" do
    check = lambda do |**query|
      at_sample_time do
        get "/api/v1/coach/lesson_links/check", headers: auth(:daniel),
            params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, student: body[:student] }.merge(query)
      end
      assert_response :ok
      response.parsed_body["confirm"]
    end

    assert_equal [ true, "Book as confirmed", "Book this lesson as confirmed?", 3 ],
                 check.call.then { [ _1["allowed"], _1["button"], _1["question"], _1["lines"].size ] }
    assert_equal({ "allowed" => false, "line" => "Lisa has 2 h of tennis credit left, which doesn't cover this lesson. Send it as a lesson link." },
                 check.call(duration_minutes: 180))
    assert_nil check.call(student: nil)
    # A time that can't be had offers nothing: the refusal says why.
    assert_nil check.call(starts_at: "2026-12-12T09:00:00+08:00")
  end

  test "the student sees it on the lesson's screen and in their notices, and a stranger doesn't" do
    book
    lesson = booked.sole
    at_sample_time { get "/api/v1/student/lessons/#{lesson.id}", headers: auth(:lisa) }
    assert_response :ok
    assert_includes response.body, "Daniel booked this lesson, paid with your credit. Free to cancel until Tue 15 Dec, 8:00 am."

    at_sample_time { get "/api/v1/student/lessons/#{lesson.id}", headers: auth(:other_coach) }
    assert_response :not_found
  end
end
