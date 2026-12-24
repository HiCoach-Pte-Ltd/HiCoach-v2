require "test_helper"
require_relative "admin_test_helper"

# A search on Coaches, Students, Lessons or Chats stays when staff change tab, and when they go back to the list from
# a page they opened from it.
class AdminListKeptTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { sign_in_staff }

  def back = css_select(".admin-back a").first["href"]

  def search(list, **typed)
    post list, params: typed
    assert_equal "as_left=1", URI(response.location).query, "what was typed isn't in the address"
    follow_redirect!
  end

  def typed = css_select("input[name=q]").first["value"].presence
  def tabs = css_select(".admin-tabs a").map { _1["href"] }

  test "no search is in an address: the forms post, and the tabs keep it" do
    [ admin_coaches_path, admin_students_path, admin_lessons_path, admin_chats_path(view: "all") ].each do |list|
      get list
      assert_select "form.admin-inline-form[method=post] input[name=q]", 1, list
    end

    search admin_coaches_path, q: "daniel"
    assert_equal "daniel", typed
    # Reported is a list of its own, with no search to keep.
    assert_equal [ admin_coaches_path(as_left: 1, view: "all"), admin_coaches_path(as_left: 1, view: "hidden"),
                   admin_coaches_path(as_left: 1, view: "verified"), admin_profile_reports_path ], tabs
    search admin_students_path, q: "lisa", view: "owes"
    assert_equal "Owes money", css_select(".admin-tabs .is-current").text
    get tabs.second
    assert_equal [ "With unused credit", "lisa" ], [ css_select(".admin-tabs .is-current").text, typed ]
    get tabs.first
    assert_equal [ "All students", "lisa" ], [ css_select(".admin-tabs .is-current").text, typed ]

    # An emptied search, and the menu's link, show everyone.
    search admin_students_path, q: ""
    assert_nil typed
    search admin_students_path, q: "lisa"
    get admin_students_path
    assert_nil typed
  end

  test "going back opens the list as it was left, each list its own" do
    get admin_coach_path(coach_profiles(:daniel))
    get back
    assert_response :ok

    search admin_coaches_path, q: "daniel", view: "verified"
    search admin_students_path, q: "lisa"
    search admin_lessons_path, q: "lisa", day: "2026-12-19"
    get admin_coach_path(coach_profiles(:daniel))
    # A form on the page comes back to it, and the way back is still there.
    post admin_coach_penalty_points_path(coach_profiles(:daniel)), params: { note: " " }
    follow_redirect!
    get back
    assert_equal [ "Verified", "daniel" ], [ css_select(".admin-tabs .is-current").text, typed ]
    get admin_student_path(users(:lisa))
    get back
    assert_equal "lisa", typed
    get admin_lesson_path(lessons(:chloe_dec_19))
    get back
    assert_equal [ "lisa", "2026-12-19" ], [ typed, css_select("input[name=day]").first["value"] ]
  end

  test "a person's lessons and chats open from their page with only their number in the address" do
    # The page shows the 50 made last, and Daniel has more lessons than that, made at the same moment.
    lessons(:chloe_dec_19).update!(created_at: 1.minute.from_now)
    lisas = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa), last_message_at: Time.current)
    get admin_coach_path(coach_profiles(:daniel))
    their = css_select("a").select { _1.text.in?([ "Their lessons", "Their chats" ]) }.map { _1["href"] }
    assert_equal [ admin_lessons_path(person: users(:daniel).id), admin_chats_path(person: users(:daniel).id, view: "all") ], their
    get their.first
    assert_equal users(:daniel).email, typed
    assert_select "a[href='#{admin_lesson_path(lessons(:chloe_dec_19))}']"
    get their.last
    assert_equal [ admin_chat_path(lisas) ], css_select("table a").map { _1["href"] }
  end

  test "going back to Chats opens the tab and the search it was left on" do
    lisas = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa), last_message_at: Time.current)
    Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:marcus), last_message_at: Time.current)

    get admin_chat_path(lisas)
    get back
    assert_equal "Not answering", css_select(".admin-tabs .is-current").text.squish.delete("0-9").strip

    search admin_chats_path, view: "all", q: "lisa"
    2.times do
      get admin_chat_path(lisas)
      get back
      assert_equal "All chats", css_select(".admin-tabs .is-current").text.squish
      assert_equal "lisa", typed
      assert_equal [ admin_chat_path(lisas) ], css_select("table a").map { _1["href"] }
    end

    get admin_chats_path(view: "dealt_with")
    get admin_chat_path(lisas)
    get back
    assert_equal "Dealt with", css_select(".admin-tabs .is-current").text.squish
    # A tab pressed after going back is that tab.
    get admin_chats_path(view: "all")
    assert_equal "All chats", css_select(".admin-tabs .is-current").text.squish
    assert_nil typed
  end

  test "a search far too long for the cookie, or not a word at all, still opens the list" do
    search admin_coaches_path, q: "a" * 6000
    assert_response :ok
    search admin_coaches_path, q: { a: "b" }
    assert_response :ok
  end
end
