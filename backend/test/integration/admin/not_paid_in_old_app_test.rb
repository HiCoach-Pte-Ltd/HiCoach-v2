require "test_helper"
require_relative "admin_test_helper"

# The lessons the old app was never paid for (Q90), which the check on the night of the move sends staff to.
class AdminNotPaidInOldAppTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { travel_to t("2026-12-14 09:00") }

  def moved(day, paid)
    create_confirmed(learner: :chloe, payer: users(:lisa), paid_in_old_app: paid, status: "completed", starts_at: t("#{day} 09:00"), ends_at: t("#{day} 10:00"))
  end

  def list(**) = get(admin_lessons_path(view: "not_paid_in_old_app", **))
  def rows = css_select("tbody tr").map { |row| row.css("td").map { _1.text.squish } }

  test "it lists only those, the latest first, with who, the coach, the day and the amount" do
    moved("2026-12-08", true)
    moved("2026-12-09", nil)
    older = moved("2026-12-10", false)
    newer = moved("2026-12-11", false)
    sign_in_staff
    list
    assert_response :ok
    lisa, daniel = users(:lisa), coach_profiles(:daniel).user
    assert_equal [ "Fri 11 Dec", "Thu 10 Dec" ].map { [ "#{_1} 2026, 9:00 am", "#{lisa.name}#{lisa.email}", daniel.name, "S$80" ] }, rows
    assert_equal [ newer, older ].map { admin_lesson_path(_1) }, css_select("td:first-child a").pluck("href")
    assert_select "td a[href=?]", admin_student_path(lisa), 2
    assert_select ".admin-main form", 0, "there is nothing to press: HiCoach charges nothing"
  end

  test "it comes a page at a time, and says so when there are none" do
    sign_in_staff
    list
    assert_select ".admin-empty", "Every lesson that finished in the old app was paid there."

    3.times { moved("2026-12-0#{_1 + 1}", false) }
    stub_const(Admin::BaseController, :ROWS_A_PAGE, 2) do
      list
      assert_equal 2, rows.size
      list(page: 2)
      assert_equal [ "Tue 1 Dec 2026, 9:00 am" ], rows.map(&:first)
    end
  end

  test "Lessons links to it once there is one" do
    sign_in_staff
    moved("2026-12-08", true)
    get admin_lessons_path
    assert_select ".admin-main a", text: "Not paid in the old app", count: 0

    moved("2026-12-09", false)
    get admin_lessons_path
    assert_select ".admin-main a[href=?]", admin_lessons_path(view: "not_paid_in_old_app"), text: "Not paid in the old app"
  end

  test "it is for staff only" do
    list
    assert_redirected_to admin_sign_in_path
  end
end
