require "test_helper"

# Who may approve the payment a lesson link needs before it is confirmed (spec, "Approving a payment with the bank").
# Daniel's link is for Wed 16 Dec at 8:00 am, S$80, so its hold is due already.
class PaymentsApprovalLinkTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def lisa = users(:lisa)
  def sarah = users(:sarah_koh)

  setup do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    [ lisa, sarah ].each { give_card(_1) }
    travel_to now
  end

  def lesson_for(student)
    LessonLinks::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(
      student: student, starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student"
    ), now: now).call.lesson
  end

  def approval(lesson, user) = Payments::Approval.new(lesson.reload, user, now: now)

  test "a link sent to Lisa is hers to approve, and nobody else's" do
    with_payments do
      lesson = lesson_for({ learner_id: learners(:chloe).id, payer_id: lisa.id })
      assert_equal [ true, false ], [ lisa, sarah ].map { approval(lesson, _1).allowed? }
      assert_equal "nothing_to_approve", assert_raises(Requests::Refused) { approval(lesson, sarah).start }.code
    end
  end

  test "a link sent to a new student: what Lisa's bank approved isn't Sarah's payment" do
    with_payments do |fake|
      lesson = lesson_for({ new: true })
      intent_id = approval(lesson, lisa).start.fetch(:intent_id)
      fake.approve(intent_id)
      assert_equal "payment_not_approved", assert_raises(Requests::Refused) { approval(lesson, sarah).finish(intent_id) }.code
      assert_equal [ "held", lisa ], approval(lesson, lisa).finish(intent_id).then { [ _1.status, _1.payer ] }
    end
  end
end
