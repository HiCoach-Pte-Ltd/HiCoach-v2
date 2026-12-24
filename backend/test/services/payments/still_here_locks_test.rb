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
end
