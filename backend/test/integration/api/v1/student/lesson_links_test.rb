require "test_helper"

# A lesson the coach sent, in the app (piece A7, server part): hicoach.app's /l/CODE as JSON, and declining it.
# Sat 12 Dec 2026, 8:45 am. Daniel sent Lisa a lesson for her daughter Chloe on Wed 16 Dec at 8:00 am.
class StudentLessonLinksApiTest < ActionDispatch::IntegrationTest
  include ExampleMatching

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false, place_chosen_by: "coach",
      location_name: "Condo court, East Coast", court_booker: "student", title: "Chloe's serve", note_for_student: "Bring water."
    )
    @link = LessonLinks::Create.new(coach_profiles(:daniel), params, now: Time.current).call
  end

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def path(action = nil) = [ "/api/v1/student/lesson_links/#{@link.display_code}", action ].compact.join("/")

  test "Lisa reads the lesson Daniel sent, with its question, Accept, Decline and the question Decline asks" do
    get path, headers: auth(:lisa)
    assert_response :ok
    body = response.parsed_body
    assert_matches_example "student_lesson_link.json", body
    assert_equal [ @link.display_code, "waiting", false, "Chloe's serve with Daniel Reyes", "Wed 16 Dec, 8:00 am" ],
                 body.values_at("code", "state", "weekly", "title", "when")
    assert_equal "Accept this lesson?", body["question"]
    assert_equal [ "Others can still book this time until you accept." ], body["lines"]
    assert_equal [ [ "When", "Wed 16 Dec, 8:00 am" ], [ "Length", "1 h" ], [ "Place", "Condo court, East Coast" ], [ "Court", "You book it" ],
                   [ "For", "Chloe" ], [ "Price", "S$80" ] ], body["rows"].map { _1.values_at("label", "value") }
    assert_equal [ { "label" => "From Daniel", "text" => "Bring water." } ], body["notes"]
    assert_equal({ "accept" => "Accept", "decline" => "Decline", "message" => "Message Daniel" }, body["buttons"])
    assert_equal({ "question" => "Decline this lesson?", "line" => "You can't undo this. Nothing is charged, and Daniel is told.",
                   "button" => "Decline", "keep" => "Keep it", "shown" => "0" }, body["decline"])
    assert_equal @link.url, body["web_url"]
    assert_equal "https://hicoach.app/chat/daniel-reyes", body["chat_url"]
  end

  test "it says when Chloe has a lesson with another coach then" do
    GuardianLink.create!(parent: users(:lisa), learner: learners(:chloe))
    create_confirmed(learner: :chloe, coach_profile: coach_profiles(:mei), payer: users(:lisa), starts_at: t("2026-12-16 08:30"), ends_at: t("2026-12-16 09:30"))
    get path, headers: auth(:lisa)
    assert_equal [ "Chloe also has a lesson with Mei on Wed 16 Dec, 8:30 am.", "Others can still book this time until you accept." ],
                 response.parsed_body["lines"]
  end

  test "the code reads in lower case without the hyphen; an unknown one is not found; signed out is refused" do
    get "/api/v1/student/lesson_links/#{@link.code.downcase}", headers: auth(:lisa)
    assert_response :ok
    get "/api/v1/student/lesson_links/AAAAABBBBB", headers: auth(:lisa)
    assert_response :not_found
    assert_equal "That link isn't right. Check it was copied in full, or ask your coach to send it again.", response.parsed_body.dig("error", "message")
    get path
    assert_response :unauthorized
  end

  test "Lisa declines: the page comes back declined, with nothing to answer, and Daniel is told" do
    post path("decline"), headers: auth(:lisa)
    assert_response :ok
    body = response.parsed_body
    assert_equal "You declined this lesson. Nothing is charged.", body["notice"]
    screen = body["lesson_link"]
    assert_equal [ "declined", "You declined this lesson" ], screen.values_at("state", "title")
    assert_equal({ "accept" => nil, "decline" => nil, "message" => "Message Daniel" }, screen["buttons"])
    assert_nil screen["decline"]
    assert_nil screen["question"]
    assert_equal "cancelled", @link.lesson.reload.status
    assert Notification.exists?(user: users(:daniel), kind: "link_declined")
  end

  test "Lisa's decline sent twice (a double tap, or an answer lost) answers as the first did, and Daniel is told once" do
    2.times do
      post path("decline"), headers: auth(:lisa)
      assert_response :ok
      assert_equal [ "You declined this lesson. Nothing is charged.", "declined" ],
                   [ response.parsed_body["notice"], response.parsed_body.dig("lesson_link", "state") ]
    end
    assert_equal 1, Notification.where(kind: "link_declined").count
  end

  test "a link Daniel took back is refused as closed, and changes nothing" do
    LessonLinks::Withdraw.call(@link.lesson, now: Time.current)
    post path("decline"), headers: auth(:lisa)
    assert_response :conflict
    assert_equal "link_closed", response.parsed_body.dig("error", "code")
    assert_equal 0, Notification.where(kind: "link_declined").count
    get path, headers: auth(:lisa)
    assert_equal [ "cancelled", nil, nil ], response.parsed_body.values_at("state", "question", "decline")
  end

  test "someone the link isn't for sees it as another account's and can't decline it" do
    get path, headers: auth(:marcus)
    assert_equal [ "other_account", nil ], response.parsed_body.values_at("state", "decline")
    assert_equal %w[When Length Price], response.parsed_body["rows"].map { _1["label"] } - [ "Court" ]
    assert_not_includes response.body, "Chloe"
    post path("decline"), headers: auth(:marcus)
    assert_response :conflict
    assert_equal "link_other_account", response.parsed_body.dig("error", "code")
    assert_equal "waiting_for_student", @link.lesson.reload.status
  end
end
