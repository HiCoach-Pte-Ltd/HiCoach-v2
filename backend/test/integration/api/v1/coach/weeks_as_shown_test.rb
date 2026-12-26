require "test_helper"

# A weekly lesson or class is made with the weeks its form said, or not at all (Shown). Sat 12 Dec 2026, 8:45 am: a
# weekly time on Wednesdays at 8:00 am, and a holiday on one of its weeks set, or taken off, on Daniel's other phone.
class CoachWeeksAsShownTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)

  FORM = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true }.freeze
  PLACE = { location_name: "Condo court, East Coast" }.freeze

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    CreditBatch.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 120,
                        added_at: t("2026-12-01 10:00"), expires_on: Date.new(2030, 1, 1))
  end

  def check(kind)
    get "/api/v1/coach/#{kind}/check", params: FORM, headers: auth(:daniel)
    response.parsed_body
  end

  def send_to(path, **form) = post("/api/v1/coach/#{path}", params: { **FORM, **PLACE, **form }, headers: auth(:daniel), as: :json)

  def lesson_form
    { student: { learner_id: learners(:chloe).id, payer_id: lisa.id }, place_chosen_by: "coach", court_booker: "student" }
  end

  def holiday(on) = CoachHoliday.create!(coach_profile: coach, starts_on: on, ends_on: on)

  # Another week left out since, then one left out no longer: refused both times, and the new check goes through.
  def assert_as_shown(kind, path, noun, made, **form)
    refused = lambda do |shown|
      assert_no_difference(made) { send_to(path, **form, shown: shown) }
      assert_equal [ 409, "shown_changed", "The weeks of this weekly #{noun} have changed, so nothing is done yet. Check them and press again." ],
                   [ response.status, *response.parsed_body["error"].values_at("code", "message") ]
    end

    before = check(kind)
    off = holiday(Date.new(2027, 1, 6))
    refused.(before["shown"])
    after = check(kind)
    assert_equal [ "You're on holiday on Wed 6 Jan, so that week is skipped." ], after["warnings"] - before["warnings"]
    off.destroy!
    refused.(after["shown"])
    assert_difference(made, 1) { send_to(path, **form, shown: check(kind)["shown"]) }
    assert_response :created
  end

  test("a lesson link") { assert_as_shown("lesson_links", "lesson_links", "lesson", "LessonLink.count", **lesson_form) }

  test("a weekly lesson booked as confirmed") { assert_as_shown("lesson_links", "lessons", "lesson", "RecurringSeries.count", **lesson_form) }

  test "a lesson sent in a chat" do
    chat = Conversation.create!(coach_profile: coach, person: lisa)
    assert_as_shown("lesson_links", "conversations/#{chat.id}/lesson_card", "lesson", "LessonLink.count", **lesson_form)
  end

  test("a class") do
    assert_as_shown("group_classes", "group_classes", "class", "GroupClassSeries.count", capacity: 2, min_students: 1,
                    rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ])
  end

  test "booked as confirmed and sent again after a lost answer: the first booking's answer, whatever the weeks are by now" do
    shown = check("lesson_links")["shown"]
    send_to("lessons", **lesson_form, shown: shown)
    assert_response :created
    first = response.parsed_body
    holiday(Date.new(2027, 1, 20))
    send_to("lessons", **lesson_form, shown: shown)
    assert_equal [ 200, first ], [ response.status, response.parsed_body ]
  end

  test "an app that sends nothing to compare goes on as before" do
    holiday(Date.new(2027, 1, 6))
    send_to("lesson_links", **lesson_form)
    assert_response :created
  end
end
