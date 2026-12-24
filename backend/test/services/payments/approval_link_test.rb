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

  # Her payment has no id at Airwallex yet, so there was nothing there to cancel. Money taken on a screen
  # that opened after that paid for nothing.
  test "Sarah accepts the lesson as Lisa's bank screen is being opened: the screen never opens, and its payment is cancelled" do
    with_payments do |fake|
      lesson = lesson_for({ new: true })
      made = fake.method(:start_payment)
      sarah_accepts = lambda do |**asked|
        made.call(**asked).tap do
          LessonLinks::Confirm.new(LessonLink.find_by!(lesson: lesson), sarah, now: now, learner_name: "Sarah").call
        end
      end
      refused = fake.stub(:start_payment, sarah_accepts) { assert_raises(Requests::Refused) { approval(lesson, lisa).start } }

      assert_equal Copy.refusal("card_hold_unavailable"), refused.message
      lisas = CardPayment.find_by!(payer: lisa)
      assert_equal [ "released", [ lisas.intent_id ] ], [ lisas.status, fake.released ]
      assert_equal [ [ sarah.id, 8000 ] ], CardPayment.where(status: "held").pluck(:payer_id, :amount_cents)
      assert_equal "link_closed", assert_raises(Requests::Refused) { LessonLinks::Confirm.new(LessonLink.find_by!(lesson: lesson), lisa, now: now, learner_name: "Lisa").call }.code
    end
  end
end
