require "test_helper"

# Money taken early that became credit (Payments::TakenEarly) is kept as a purchase with no package. Booking with that
# credit works in the app and on hicoach.app, beside the lines about packages that renew (Packages::Renewals).
class EarlyCreditBookingTest < ActionDispatch::IntegrationTest
  PICKED = { length: "60", times: [ "2026-12-20T09:00:00+08:00" ] }.freeze

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    sarah.update!(password: "correct-horse")
    give_card(sarah)
    @bank = Payments.gateway = Payments::Fake.new
    cancel_a_lesson_paid_early
  end
  teardown { Payments.gateway = nil }

  test "the app and hicoach.app both price the new lesson, and it is booked with the credit" do
    get "/api/v1/student/coaches/daniel-reyes/booking/details", params: PICKED, headers: auth(:sarah_koh)
    assert_response :ok
    assert_includes response.body, "1 h of your credit is used"

    post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: "/daniel-reyes" }
    get "/daniel-reyes/money", params: PICKED
    assert_response :ok
    assert_includes response.body, "1 h of your credit is used"

    post "/daniel-reyes/book", params: PICKED
    assert_equal 60, Lesson.where(payer: sarah, status: "waiting_for_coach").sole.reserved_credit_minutes
  end

  private

  def sarah = users(:sarah_koh)

  # The bank's screen takes the S$80 for a lesson five days on, and she cancels in time.
  def cancel_a_lesson_paid_early
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call
    Lessons::CancelByStudent.new(sarah, lesson.reload, scope: "this_lesson", now: Time.current).call
    assert_equal [ 60 ], CreditBatch.where(payer: sarah).pluck(:minutes)
  end
end
