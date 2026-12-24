require "test_helper"
require "support/at_once"

# Staff press "Settled" on money taken for Ann's place in Mia's class at the moment HiCoach sends it back to her card: it
# is one or the other, never both, or she would have it twice.
class PaymentsPlaceMoneyBackLocksTest < ActiveSupport::TestCase
  include AtOnce

  setup do
    group_class = group_class("2027-01-13 10:00", weekly: false)
    join(group_class, @ann)
    place = group_class.places.sole
    travel_to t("2027-01-08 10:00")
    intent = Payments::ClassApproval.new(place, ann, now: now).start.fetch(:intent_id)
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.captured << [ intent, 6000 ]
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
    GroupClasses::Leave.new(group_class, ann, learner_id: place.learner_id, scope: "this_class", now: now).call
    # As the job does: she has left, so it paid for nothing.
    Payments::ReleaseHold.new(CardPayment.find_by!(intent_id: intent), now: now).call
  end

  def left = LeftOverPayment.sole
  def settle = left.settle(by: staff)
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
    wait_until("the other waits") { waiting_for_a_row.positive? }
    go << true
    answers(saving, other)
    CardRefundsJob.perform_now
  end

  test "staff mark it settled as it is about to be sent back: nothing is sent" do
    as_it_is_saved(-> { settle }, -> { send_back })
    assert_equal [ true, nil ], [ left.settled?, left.card_refund_id ]
    assert_empty CardRefund.all
    assert_empty @bank.refunds
  end

  test "it is on its way to the card as staff mark it settled: it goes back, once, and isn't marked" do
    marked = nil
    as_it_is_saved(-> { send_back }, -> { marked = settle })
    assert_equal [ false, false, CardRefund.sole.id ], [ marked, left.settled?, left.card_refund_id ]
    assert_equal [ 6000 ], @bank.refunds.values.map { _1[:amount_cents] }
  end
end
