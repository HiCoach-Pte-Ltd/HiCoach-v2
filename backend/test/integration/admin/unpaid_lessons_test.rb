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
  end
end
