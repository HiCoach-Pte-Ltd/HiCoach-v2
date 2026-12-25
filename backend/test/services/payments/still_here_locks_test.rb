require "test_helper"
require "support/at_once"

# HiCoach decides that a class went ahead after all for Ann's place, whose S$60 was to go back to her card, at the moment
# that money is sent back, or that staff decide the same twice (Payments::StillHere): the money pays or goes back, never both.
class PaymentsStillHereLocksTest < ActiveSupport::TestCase
  include AtOnce

  setup do
    group_class = group_class("2027-01-13 10:00", weekly: false)
    join(group_class, @ann)
    @place = group_class.places.sole
    travel_to t("2027-01-08 10:00")
    intent = Payments::ClassApproval.new(@place, ann, now: now).start.fetch(:intent_id)
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.captured << [ intent, 6000 ]
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
    GroupClasses::Leave.new(group_class, ann, learner_id: @place.learner_id, scope: "this_class", now: now).call
    Payments::ReleaseHold.new(CardPayment.find_by!(intent_id: intent), now: now).call
    @payment = CardPayment.find_by!(intent_id: intent)
  end

  def use = Payments::StillHere.use(GroupClassPlace.find(@place.id), now: now)
  def send_back = Payments::PlaceMoneyBack.call(now: now)

  # The first has done its part and not yet saved it when the second comes.
  def as_it_is_saved(first, second)
    @answers = Queue.new
    done, go = Queue.new, gate
    saving = side do
      ActiveRecord::Base.transaction do
        first.call
        done << true
        go.pop
      end
    end
    assert done.pop(timeout: 5)
    other = side(&second)
    wait_until("the other waits") { waiting_for_a_row.positive? || waiting_for_a_coach.positive? }
    go << true
    answers(saving, other)
    CardRefundsJob.perform_now
  end

  def assert_it_pays
    assert_equal [ "held", 6000 ], @payment.reload.values_at(:status, :charged_cents)
    assert_equal [ 0, 0, {} ], [ LeftOverPayment.count, CardRefund.count, @bank.refunds ]
  end

  test "it is about to pay as it would be sent back: it pays, and nothing is sent" do
    as_it_is_saved(-> { use }, -> { send_back })
    assert_it_pays
  end

  test "it is about to be sent back as it would pay: it goes back, once, and doesn't pay" do
    as_it_is_saved(-> { send_back }, -> { use })
    assert_equal "returned", @payment.reload.status
    assert_equal [ 6000 ], @bank.refunds.values.map { _1[:amount_cents] }
  end

  test "two answers at once: it waits to pay once" do
    as_it_is_saved(-> { use }, -> { use })
    assert_it_pays
  end

  test "its refund was turned down, and staff send that again as it would pay: it pays, and nothing more is sent" do
    send_back
    CardRefundsJob.perform_now
    refund = CardRefund.sole
    @bank.refund_becomes(refund.airwallex_id, "FAILED", failure_reason: "closed")
    CardRefundsJob.perform_now
    said = nil
    as_it_is_saved(-> { use }, -> { said = assert_raises(Admin::Refused) { Payments::SendRefund.again!(CardRefund.find(refund.id), by: staff) }.message })
    assert_equal [ "That refund isn't waiting to be sent again.", "dropped", "held" ], [ said, refund.reload.status, @payment.reload.status ]
    assert_equal [ "FAILED" ], @bank.refunds.values.map { _1[:state] }
  end

  # Mia was there after all, Ann's card said no, and then the refund of her first S$80 failed: she owes S$80, and HiCoach
  # has S$80 of hers.
  def owed_with_a_failed_refund
    lesson = Lesson.create!(coach_profile: @mia, sport: @tennis, learner: own(ann), payer: ann, starts_at: t("2027-01-07 10:00"), ends_at: t("2027-01-07 11:00"),
                            status: "completed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    UnpaidCharge.create!(lesson: lesson, payer: ann, amount_cents: 8000, reason: "insufficient_funds")
    payment = CardPayment.create!(lesson: lesson, payer: ann, payment_card: ann.payment_cards.first, intent_id: "int_first", amount_cents: 8000,
                                  charged_cents: 8000, status: "returned", held_at: t("2027-01-06 10:00"), settled_at: t("2027-01-08 00:10"))
    refund = payment.card_refunds.create!(amount_cents: 8000, status: "failed", airwallex_id: "rfd_first", airwallex_status: "FAILED", failed_at: now)
    LeftOverPayment.create!(card_payment: payment, amount_cents: 8000, why: LeftOverPayment::ASKED_FOR, taken_at: t("2027-01-07 11:00"), card_refund: refund)
    [ lesson, payment ]
  end

  # Pay now has read that S$80 is left over, and not yet that its refund failed, when somebody else makes it pay.
  def as_pay_now_reads(other)
    @answers = Queue.new
    arrived, go = Queue.new, gate
    stop = lambda do |*, event|
      next unless Thread.current[:held_up] && event[:sql].include?('FROM "card_disputes"')

      Thread.current[:held_up] = false
      arrived << true
      go.pop
    end
    ActiveSupport::Notifications.subscribed(stop, "sql.active_record") do
      paying = side do
        Thread.current[:held_up] = true
        Payments::Unpaid.pay(ann, now: now)
      end
      assert arrived.pop(timeout: 5), "Pay now never looked at what is left over"
      second = side(&other)
      wait_until("the other is done") { !second.alive? }
      go << true
      answers(paying, second)
    end
  end

  test "she presses Pay now as the 5-minute job, or staff's Mark as paid, makes the money pay: it pays what she owes, once" do
    going_through = "A card payment for that lesson is going through right now. Look again in a minute."
    { -> { Payments::StillHere.call(now: now) } => :done,
      -> { Payments::Unpaid.mark_paid(UnpaidCharge.sole, to: "hicoach", by: staff, now: now) } => going_through }.each do |other, answer|
      lesson, payment = owed_with_a_failed_refund
      assert_equal [ answer, :done ].map(&:to_s).sort, as_pay_now_reads(other).map(&:to_s).sort
      assert_equal [ "charged", 8000, true ], [ payment.reload.status, payment.charged_cents, UnpaidCharge.sole.paid? ]
      assert_equal [ 7612 ], CoachEarning.where(lesson: lesson).pluck(:amount_cents)
      assert_equal [ [ 6000 ], 0, 0 ], [ @bank.captured.map(&:last), CreditBatch.count, LeftOverPayment.where(card_payment: payment).count ]
      [ CoachEarning, UnpaidCharge, CardRefund, Notification ].each(&:delete_all)
      payment.destroy!
      lesson.destroy!
    end
  end
end
