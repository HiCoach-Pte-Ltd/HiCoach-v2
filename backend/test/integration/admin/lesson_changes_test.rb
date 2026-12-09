require "test_helper"
require_relative "admin_test_helper"

# Changing an upcoming lesson from the admin panel (spec, students piece, decided by Joshua on
# 9 Dec 2026): the Change link on the student's page, the form, and its answers.
class AdminLessonChangesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)
  def lesson = lessons(:chloe_dec_19)
  def page = CGI.unescapeHTML(response.body)
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  test "signed out, the form and the change ask to sign in" do
    get new_admin_lesson_change_path(lesson)
    assert_redirected_to admin_sign_in_path
    post admin_lesson_change_path(lesson), params: { date: "2026-12-18", time: "11:00", reason: "Agreed" }
    assert_redirected_to admin_sign_in_path
    assert_equal t("2026-12-19 11:00"), lesson.reload.starts_at
  end

  test "from the student's page staff open the form and change the lesson" do
    sign_in_staff
    at_sample_time { get admin_student_path(lisa) }
    assert_includes page, new_admin_lesson_change_path(lesson)

    at_sample_time { get new_admin_lesson_change_path(lesson) }
    assert_response :ok
    assert_includes page, "Chloe's tennis with Daniel Reyes"
    assert_includes page, %(value="2026-12-19")
    assert_includes page, %(value="11:00")
    assert_includes page, "This and later lessons of the weekly lesson"

    at_sample_time do
      post admin_lesson_change_path(lesson), params: { scope: "this_lesson", date: "2026-12-18", time: "11:00", minutes: "90",
                                                       reason: "Both agreed in WhatsApp" }
    end
    assert_redirected_to admin_student_path(lisa, anchor: "upcoming")
    assert_equal "The lesson is changed. Daniel Reyes and Lisa Moh are told.", flash[:notice]
    assert_equal [ t("2026-12-18 11:00"), t("2026-12-18 12:30") ], [ lesson.reload.starts_at, lesson.ends_at ]

    at_sample_time { get new_admin_lesson_change_path(lesson) }
    assert_includes page, "Changed before"
    assert_includes page, "Both agreed in WhatsApp"
  end

  test "a refusal goes back to the form with the reason, and nothing changes" do
    sign_in_staff
    at_sample_time do
      post admin_lesson_change_path(lesson), params: { date: "2026-12-25", time: "11:00", reason: "Agreed" }
    end
    assert_redirected_to new_admin_lesson_change_path(lesson)
    assert_equal "Not changed: Daniel Reyes is on holiday then.", flash[:alert]

    at_sample_time { post admin_lesson_change_path(lesson), params: { date: "2026-12-19", time: "11:00", minutes: "60", reason: "Agreed" } }
    assert_equal "Change the day, time, length or place.", flash[:alert]
    assert_equal t("2026-12-19 11:00"), lesson.reload.starts_at
  end

  test "place search answers staff with suggestions and tickets" do
    sign_in_staff
    with_places do
      post admin_places_path, params: { q: "kallang tennis", session: "typing-1" }, as: :json
      assert_response :ok
      assert_equal [ "Kallang Tennis Centre" ], response.parsed_body["suggestions"].map { _1["name"] }
      assert response.parsed_body["suggestions"].first["ticket"].present?
    end
    post admin_places_path, params: { q: "kallang tennis" }, as: :json
    assert_response :service_unavailable
  end
end
