require "test_helper"
require_relative "admin_test_helper"

# A search on Coaches, Students, Lessons or Chats stays when staff change tab, and when they go back to the list from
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

  test "going back to Chats opens the tab and the search it was left on, with the search out of the address" do
    lisas = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa), last_message_at: Time.current)
    Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:marcus), last_message_at: Time.current)

    get admin_chat_path(lisas)
    get back
    assert_equal "Not answering", css_select(".admin-tabs .is-current").text.squish.delete("0-9").strip

    get admin_chats_path(view: "all", q: "lisa")
    2.times do
      get admin_chat_path(lisas)
      assert_not_includes back, "lisa"
      get back
      assert_equal "All chats", css_select(".admin-tabs .is-current").text.squish
      assert_equal "lisa", css_select("input[name=q]").first["value"]
      assert_equal [ admin_chat_path(lisas) ], css_select("table a").map { _1["href"] }
    end

    get admin_chats_path(view: "dealt_with")
    get admin_chat_path(lisas)
    get back
    assert_equal "Dealt with", css_select(".admin-tabs .is-current").text.squish
    # A tab pressed after going back is that tab.
    get admin_chats_path(view: "all")
    assert_equal "All chats", css_select(".admin-tabs .is-current").text.squish
    assert_nil css_select("input[name=q]").first["value"].presence
  end

  test "a search far too long for the cookie, or not a word at all, still opens the list" do
    get admin_coaches_path(q: "a" * 6000)
    assert_response :ok
    get admin_coaches_path(q: { a: "b" })
    assert_response :ok
  end
end
