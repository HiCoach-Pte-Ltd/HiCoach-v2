require "test_helper"
require_relative "admin_test_helper"

# The admin panel's top bar: every page link is in a labelled nav landmark, and signed-out staff see no links.
class AdminNavTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  LINKS = [ "Chats", "Chat log", "Reviews", "Coaches", "Students", "Lessons", "Response times", "Sports", "Banners",
            "Promo codes", "Fee", "App versions", "Payouts", "Unpaid", "Disputes", "Disagreements", "Renewals", "Close HiCoach", "Timed work",
            "Staff" ].freeze

  test "signed in, every admin page link is in the Admin nav, and the current page is marked" do
    sign_in_staff
    get admin_payouts_path
    assert_response :ok
    assert_select "nav[aria-label=Admin]" do
      assert_equal LINKS, css_select("nav[aria-label=Admin] a").map { |a| a.text.sub(/ \(\d+\)\z/, "") }
      assert_select "a.is-current", "Payouts"
      assert_select "a[aria-current]", count: 1
      assert_select "a[aria-current=page]", "Payouts"
    end
    assert_select "header form button", "Sign out"
  end

  test "a screen reader hears which list is open, and on a page under one, which part of the panel it is in" do
    sign_in_staff
    { admin_students_path(view: "owes") => "Owes money", admin_coaches_path(view: "hidden") => "Hidden from search", admin_chats_path(view: "all") => "All chats",
      admin_reviews_path(view: "dealt_with") => "Dealt with", admin_profile_reports_path(view: "dealt_with") => "Dealt with" }.each do |path, tab|
      get path
      assert_equal [ tab ], css_select(".admin-tabs a[aria-current=page]").map { _1.text.squish }
    end
    get admin_student_path(users(:lisa))
    assert_equal [ [ "Students", "true" ] ], css_select("a[aria-current]").map { [ _1.text, _1["aria-current"] ] }
  end

  test "every page signed in switches a form's buttons off while it is on its way, so a double click sends it once" do
    sign_in_staff
    get admin_staff_index_path
    assert_select "script", text: /addEventListener\("submit".*disabled = true/m, count: 1
  end

  test "a phone's Menu button opens the links and says how much waits on staff" do
    sign_in_staff
    get admin_staff_index_path
    assert_select "button.admin-menu[aria-controls=admin-nav][aria-expanded=false]", "Menu"
    assert_select "nav#admin-nav"

    UnpaidCharge.create!(lesson: lessons(:chloe_dec_19), payer: users(:lisa), amount_cents: 8000, reason: "issuer_declined")
    get admin_staff_index_path
    assert_select "button.admin-menu", "Menu (1)"
  end

  test "a reported chat and a reported coach are counted on their links, which open them, and in the Menu's number" do
    sign_in_staff
    ChatReport.create!(conversation: Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa)), reporter: users(:lisa), reported_by: "student", reason: "Rude words")
    ProfileReport.create!(coach_profile: coach_profiles(:daniel), reporter: users(:lisa), reason: "Not his photo")
    get admin_staff_index_path
    links = css_select("nav#admin-nav a").to_h { [ _1.text, _1["href"] ] }
    assert_equal [ admin_chats_path(view: "reported"), admin_profile_reports_path ], links.values_at("Chats (1)", "Coaches (1)")
    assert_select "button.admin-menu", "Menu (2)"
  end

  test "signed out, the sign-in page has no nav" do
    get admin_sign_in_path
    assert_select "nav", count: 0
  end
end
