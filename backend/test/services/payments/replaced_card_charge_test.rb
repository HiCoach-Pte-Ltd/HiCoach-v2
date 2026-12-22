require "test_helper"

# A lesson of any student that reaches its charge with a payment still waiting on a card since replaced.
class Payments::ReplacedCardChargeTest < ActiveSupport::TestCase
  def sarah = users(:sarah_koh)

  setup do
    travel_to t("2026-12-13 08:05")
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-13 07:00"), ends_at: t("2026-12-13 08:00"))
    @old = give_card(sarah)
  end

  def waiting(fake, status: "needs_action")
    intent = fake.create_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 8000, order_id: "lesson")
    fake.approve(intent) if status == "held"
    CardPayment.create!(lesson: @lesson, payer: sarah, payment_card: @old, status: status, amount_cents: 8000, intent_id: intent, held_at: (Time.current if status == "held"))
  end

  def replace_card = @old.update!(status: "replaced").then { give_card(sarah) }

  test "the approval is let go and the card they have now pays" do
    with_payments do |fake|
      first = waiting(fake)
      card = replace_card
      CardChargesJob.perform_now
      assert_equal [ first.intent_id ], fake.released
      assert_equal card, @lesson.card_payments.find_by!(status: "charged").payment_card
      assert_nil @lesson.reload.unpaid_charge
    end
  end

  test "with the same card, or with none, the approval stays open and the lesson is owed" do
    [ -> { }, -> { @old.update!(status: "disabled") } ].each do |change|
      with_payments do |fake|
        payment = waiting(fake)
        change.call
        CardChargesJob.perform_now
        assert_empty fake.released
        assert_equal "needs_approval", @lesson.reload.unpaid_charge.reason
        @lesson.unpaid_charge.destroy!
        payment.destroy!
        @lesson.update!(status: "confirmed")
      end
    end
  end

  test "money already held on the old card is taken from it" do
    with_payments do |fake|
      held = waiting(fake, status: "held")
      replace_card
      CardChargesJob.perform_now
      assert_empty fake.released
      assert_equal "charged", held.reload.status
    end
  end
end
