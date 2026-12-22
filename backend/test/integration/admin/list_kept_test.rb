require "test_helper"
require_relative "admin_test_helper"

# A search on Coaches, Students or Lessons stays when staff change tab, and when they go back to the list from
# a page they opened from it.
class AdminListKeptTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { sign_in_staff }

  def back = css_select(".admin-back a").first["href"]

  test "changing tab keeps the search" do
    get admin_coaches_path(q: "daniel")
    # Reported is a list of its own, with no search to keep.
    assert_equal [ admin_coaches_path(q: "daniel"), admin_coaches_path(q: "daniel", view: "hidden"), admin_coaches_path(q: "daniel", view: "verified"),
                   admin_profile_reports_path ],
                 css_select(".admin-tabs a").map { _1["href"] }
    get admin_students_path(q: "lisa", view: "owes")
    assert_equal [ admin_students_path(q: "lisa"), admin_students_path(q: "lisa", view: "credit"), admin_students_path(q: "lisa", view: "owes") ],
                 css_select(".admin-tabs a").map { _1["href"] }
    get admin_coaches_path
    assert_equal admin_coaches_path, css_select(".admin-tabs a").first["href"]
  end

  test "going back opens the list as it was left, each list its own" do
    get admin_coach_path(coach_profiles(:daniel))
    assert_equal admin_coaches_path, back

    get admin_coaches_path(q: "daniel", view: "verified")
    get admin_students_path(q: "lisa")
    get admin_lessons_path(q: "lisa", day: "2026-12-19")
    get admin_coach_path(coach_profiles(:daniel))
    assert_equal admin_coaches_path(q: "daniel", view: "verified"), back
    get admin_student_path(users(:lisa))
    assert_equal admin_students_path(q: "lisa"), back
    get admin_lesson_path(lessons(:chloe_dec_19))
    assert_equal admin_lessons_path(day: "2026-12-19", q: "lisa"), back

    # A form on the page comes back to it, and the way back is still there.
    post admin_coach_penalty_points_path(coach_profiles(:daniel)), params: { note: " " }
    follow_redirect!
    assert_equal admin_coaches_path(q: "daniel", view: "verified"), back
  end

  test "a search far too long for the cookie, or not a word at all, still opens the list" do
    get admin_coaches_path(q: "a" * 6000)
    assert_response :ok
    get admin_coaches_path(q: { a: "b" })
    assert_response :ok
  end
end
