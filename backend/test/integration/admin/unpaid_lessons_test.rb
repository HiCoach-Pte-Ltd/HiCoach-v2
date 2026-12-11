require "test_helper"
require_relative "admin_test_helper"

# Unpaid lessons in the admin panel (spec, "A lesson that is still unpaid", decided 9 Dec 2026):
# how HiCoach's staff are told about a lesson that went ahead and isn't paid for.
class AdminUnpaidLessonsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)

  # Chloe's lesson on Thu 10 Dec, paid by Lisa, whose card was declined after it: S$80 owed.
  def owed_lesson
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed",
                              starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
  end

  test "signed out, the page asks to sign in" do
    get admin_unpaid_lessons_path
    assert_redirected_to admin_sign_in_path
  end

  test "the page lists what is owed, the bar counts it, and a paid one moves down" do
    sign_in_staff
    get admin_unpaid_lessons_path
    assert_response :ok
    assert_includes response.body, "Nothing is owed."
    assert_includes response.body, ">Unpaid</a>"

    owed = owed_lesson
    get admin_unpaid_lessons_path
    assert_includes response.body, "Unpaid (1)"
    [ lisa.name, lisa.email, learners(:chloe).name, "Daniel Reyes", "S$80", "issuer declined", "Thu 10 Dec 2026, 10:00 am" ].each do |text|
      assert_includes response.body, text
    end
    assert_not_includes response.body, "Nothing is owed."
    assert_not_includes response.body, "Paid since"

    owed.update!(paid_at: t("2026-12-12 09:00"))
    get admin_unpaid_lessons_path
    assert_includes response.body, "Nothing is owed."
    assert_includes response.body, "Paid since"
    assert_includes response.body, "Sat 12 Dec 2026, 9:00 am"
    assert_includes response.body, ">Unpaid</a>"

    owed.update!(paid_to: UnpaidCharge::CREDIT)
    get admin_unpaid_lessons_path
    assert_includes response.body, "With credit from a renewed package"
  end

  def page
    get admin_unpaid_lessons_path
    assert_response :ok
    CGI.unescapeHTML(response.body)
  end

  def back_on_the_page
    assert_redirected_to admin_unpaid_lessons_path
    follow_redirect!
    CGI.unescapeHTML(response.body)
  end

  test "an approver has HiCoach pay the coach, then marks the lesson paid to HiCoach" do
    owed = owed_lesson
    staff = sign_in_approver
    body = page
    [ "Paid to HiCoach", "Paid the coach directly", "HiCoach pays the coach",
      "Pay Daniel Reyes S\\$76.12 from HiCoach for this lesson? #{lisa.name} still owes S\\$80." ].each do |text|
      assert_includes body, text
    end
    assert_not_includes body, "Only staff named to approve payouts"
    # The apostrophe in "Lisa Moh's" is escaped (and $ too), so the browser shows the question instead of failing on it.
    assert_includes body, "confirm('Mark #{lisa.name}\\'s S\\$80 as paid to HiCoach? Daniel Reyes is paid S\\$76.12 as usual.')"

    post cover_admin_unpaid_lesson_path(owed)
    body = back_on_the_page
    assert_includes body, "HiCoach has paid Daniel Reyes S$76.12 for the lesson. #{lisa.name} still owes S$80."
    assert_includes body, "Paid by HiCoach (S$76.12): Sam Staff"
    assert_includes body, "Unpaid (1)"
    # The coach is paid already, so cash to the coach can't be marked, nor can HiCoach pay twice.
    assert_not_includes body, "Paid the coach directly"
    assert_not_includes body, "HiCoach pays the coach</button>"
    assert_equal [ staff, 7612 ], [ owed.reload.covered_by, coach_profiles(:daniel).coach_earnings.find_by!(lesson: owed.lesson).amount_cents ]

    post paid_admin_unpaid_lesson_path(owed), params: { to: "hicoach" }
    body = back_on_the_page
    assert_includes body, "#{lisa.name}'s S$80 is marked as paid to HiCoach."
    assert_includes body, "Nothing is owed."
    assert_includes body, "To HiCoach, marked by Sam Staff"
    assert_includes body, "HiCoach paid the coach first"
    assert_equal 1, CoachEarning.where(lesson: owed.lesson).count
  end

  test "an approver marks a lesson as paid to the coach in person" do
    owed = owed_lesson
    sign_in_approver
    post paid_admin_unpaid_lesson_path(owed), params: { to: "coach" }
    body = back_on_the_page
    assert_includes body, "#{lisa.name}'s S$80 is marked as paid to Daniel Reyes."
    assert_includes body, "To the coach in person, marked by Sam Staff"
    assert_not CoachEarning.exists?(lesson: owed.lesson)

    # Marking it again is refused.
    post paid_admin_unpaid_lesson_path(owed), params: { to: "hicoach" }
    assert_includes back_on_the_page, "That lesson is paid already."
  end

  test "staff not named to approve payouts see the page but not the buttons, and can't use them" do
    owed = owed_lesson
    sign_in_staff
    body = page
    assert_includes body, "Only staff named to approve payouts can do these."
    assert_not_includes body, "Paid to HiCoach"

    post cover_admin_unpaid_lesson_path(owed)
    assert_includes back_on_the_page, Payments::Unpaid::APPROVERS_ONLY
    post paid_admin_unpaid_lesson_path(owed), params: { to: "coach" }
    assert_includes back_on_the_page, Payments::Unpaid::APPROVERS_ONLY
    assert_not owed.reload.covered?
    assert_not owed.paid?
  end

  test "signed out, nothing can be marked" do
    owed = owed_lesson
    post cover_admin_unpaid_lesson_path(owed)
    assert_redirected_to admin_sign_in_path
    post paid_admin_unpaid_lesson_path(owed), params: { to: "hicoach" }
    assert_redirected_to admin_sign_in_path
    assert_not owed.reload.paid?
  end
end
