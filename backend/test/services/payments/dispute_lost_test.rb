require "test_helper"

# The bank decides for the student (spec, "Chargebacks in the app"). The coach was told that the money goes back to
# them if the dispute is won, so they are told when it doesn't.
class PaymentsDisputeLostTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def daniel = coach_profiles(:daniel)

  test "a dispute that is lost: the coach is told once that the money doesn't come back, and it stays off the wallet" do
    give_card(users(:sarah_koh))
    with_payments do |fake|
      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"))
      Payments::PlaceHold.new(lesson, now: t("2026-12-05 10:00")).call
      payment = Payments::Charge.new(lesson, now: t("2026-12-08 11:02")).call
      lesson.update!(status: "completed")
      before = Coach::Wallet.available_cents(daniel, now)
      dispute = lambda do |status, at|
        fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: at).call
      end
      told = -> { Notification.where(user: daniel.user, kind: "lesson_dispute_lost") }

      dispute["REQUIRES_RESPONSE", now]
      assert_empty told.call
      2.times { dispute["LOST", now + 1.day] }
      assert_equal [ lesson, 8000, "Sarah Koh" ], [ told.call.sole.lesson, *told.call.sole.data.values_at("amount_cents", "student_name") ]
      assert_equal before - 8000, Coach::Wallet.available_cents(daniel, now)
    end
  end
end
