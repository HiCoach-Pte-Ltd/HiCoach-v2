require "test_helper"

# "Student didn't show up" in the coach's app: Chloe's lesson with Daniel, today 11:00 am to 12:00 pm, which
# Lisa pays for.
class CoachStudentNoShowsApiTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def path = "/api/v1/coach/lessons/#{lesson.id}"
  def body = response.parsed_body
  def error_code = body.dig("error", "code")
  def record(as: :daniel, at: "2026-12-12 11:20") = travel_to(t(at)) { post "#{path}/student_no_show", headers: auth(as) }
  def undo(as: :daniel, at: "2026-12-12 11:30") = travel_to(t(at)) { delete "#{path}/student_no_show", headers: auth(as) }

  def details(at:)
    travel_to(t(at)) { get path, headers: auth(:daniel) }
    body
  end

  test "the action is offered from the lesson's start until 48 hours after its end" do
    offered = [ "2026-12-12 10:59", "2026-12-12 11:00", "2026-12-14 11:59", "2026-12-14 12:00" ].map do |at|
      details(at: at)["actions"].include?("student_no_show")
    end
    assert_equal [ false, true, true, false ], offered
    assert_nil body["student_no_show"]
  end

  test "recording it answers with the lesson, which says so and can be undone" do
    record
    assert_response :ok
    assert_equal({ "recorded_at" => "2026-12-12T11:20:00+08:00",
                   "line" => "Chloe didn't show up. You recorded it on Sat 12 Dec, 11:20 am.",
                   "note" => "Lisa isn't told, and the payment doesn't change. HiCoach can see it if the lesson is disputed." },
                 body["student_no_show"])
    assert_equal [ false, true ], %w[student_no_show undo_student_no_show].map { body["actions"].include?(_1) }
    assert_equal "confirmed", body["lesson"]["status"]
    undo
    assert_response :ok
    assert_nil body["student_no_show"]
    assert_equal [ true, false ], %w[student_no_show undo_student_no_show].map { body["actions"].include?(_1) }
  end

  test "after the 48 hours the record stays and can't be undone" do
    record
    shown = details(at: "2026-12-14 12:00")
    assert shown["student_no_show"]
    assert_not_includes shown["actions"], "undo_student_no_show"
    undo(at: "2026-12-14 12:00")
    assert_response :conflict
    assert_equal "cant_undo_no_show", error_code
  end

  test "it is refused before the start" do
    record(at: "2026-12-12 10:59")
    assert_response :conflict
    assert_equal "cant_record_no_show", error_code
  end

  test "only the lesson's coach: another coach, Lisa and someone signed out can't" do
    { other_coach: :not_found, lisa: :forbidden }.each do |who, status|
      record(as: who)
      assert_response status
    end
    travel_to(t("2026-12-12 11:20")) { post "#{path}/student_no_show" }
    assert_response :unauthorized
    assert_nil lesson.reload.student_no_show_at
    record
    undo(as: :other_coach)
    assert_response :not_found
    assert lesson.reload.student_no_show_at
  end

  # What Lisa reads, before and after: her app's lesson, Lessons, History and Home, her notices, and
  # hicoach.app's lesson page.
  test "nothing Lisa sees changes" do
    see = lambda do
      travel_to(t("2026-12-12 13:00")) do
        headers = auth(:lisa)
        answers = [ "lessons/#{lesson.id}", "lessons", "lessons/history", "home" ].map do |page|
          get "/api/v1/student/#{page}", headers: headers
          assert_response :ok, page
          body
        end
        get "/api/v1/notifications", headers: headers
        answers << body
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
        get "/home/lessons/#{lesson.id}"
        assert_response :ok
        answers << css_select("main").text.squish
      end
    end
    before = see.call
    record
    assert_response :ok
    assert_equal before, see.call
  end
end
