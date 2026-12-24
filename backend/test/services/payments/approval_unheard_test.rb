require "test_helper"

# The bank has approved a payment and Airwallex's message about it hasn't reached HiCoach, and the student presses
# "Approve with your bank" again (spec, "Approving a payment with the bank"). What was approved is used: letting it go
# would leave nothing held once they closed the new form. Sarah's S$80 lesson is on Tue 15 Dec.
class PaymentsApprovalUnheardTest < ActiveSupport::TestCase
  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def earned = CoachEarning.where(coach_profile: daniel, lesson: @lesson).pluck(:amount_cents)
  def payments = CardPayment.where(payer: sarah).pluck(:intent_id, :status).sort_by { |id, _| id[/\d+/].to_i }

  setup do
    travel_to t("2026-12-12 08:45")
    give_card(sarah)
    @bank = Payments.gateway = Payments::Fake.new
  end
  teardown { Payments.gateway = nil }

  def lesson(**attributes)
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), **attributes)
  end

  def start(cents = 8000) = Payments::Approval.new(Lesson.find(@lesson.id), sarah, now: Time.current).start(shown_cents: cents).fetch(:intent_id)
  def pressed_again = assert_raises(Payments::Approval::Approved) { start }.then { [ _1.code, _1.message ] }

  def owed_lesson
    lesson(status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: @lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
  end

  test "a hold the bank approved is kept, and she reads that it is held" do
    lesson
    first = start
    @bank.approve(first)
    assert_equal [ "nothing_to_approve", "Payment for Tue 15 Dec, 10:00 am approved. S$80 is held on your card, not taken." ], pressed_again
    assert_equal [ [ [ first, "held" ] ], [], [ [ first, 8000 ] ] ], [ payments, @bank.released, @bank.held ]
    # Airwallex's message comes after all.
    Payments::Sync.new(CardPayment.sole, now: Time.current).call
    assert_equal [ [ first, "held" ] ], payments
  end

  test "pressed twice at once: one screen opens, and the other payment is cancelled" do
    lesson
    made = @bank.method(:start_payment)
    second = nil
    pressed_twice = lambda do |**asked|
      made.call(**asked).tap { second ||= (second = :pressed) && start }
    end
    refused = @bank.stub(:start_payment, pressed_twice) { assert_raises(Requests::Refused) { start } }
    assert_equal "card_hold_unavailable", refused.code
    first = (payments.map(&:first) - [ second ]).sole
    assert_equal [ [ [ first, "released" ], [ second, "needs_action" ] ], [ first ] ], [ payments, @bank.released ]
  end

  test "the same for a lesson that is owed: the hold pays for it, once, and the coach earns S$76.12" do
    owed = owed_lesson
    first = start
    @bank.approve(first)
    assert_equal [ "nothing_to_approve", "S$80 paid. Thank you." ], pressed_again
    assert_equal "nothing_to_approve", assert_raises(Requests::Refused) { start }.code
    assert owed.reload.paid?
    assert_equal [ [ [ first, 8000 ] ], [], [ 7612 ] ], [ @bank.captured, @bank.released, earned ]
  end

  # Her saved card is refused, as it would be without her there: only what she approves pays.
  { "ahead" => -> { lesson }, "that is owed" => -> { owed_lesson } }.each do |which, make|
    test "a lesson #{which} that costs S$160 by the second press: the S$80 is let go, and she approves S$160" do
      instance_exec(&make)
      first = start
      @bank.approve(first)
      @lesson.update!(ends_at: @lesson.ends_at + 1.hour)
      @lesson.unpaid_charge&.update!(amount_cents: 16_000)
      @bank.decline_with = "issuer_declined"
      second = start(16_000)
      assert_equal [ [ [ first, "released" ], [ second, "needs_action" ] ], [ first ], [] ], [ payments, @bank.released, @bank.captured ]
      @bank.approve(second)
      Payments::Approval.new(Lesson.find(@lesson.id), sarah, now: Time.current).finish(second)
      if which == "ahead"
        assert_equal [ [ second, 16_000 ] ], @bank.held
      else
        assert_equal [ [ [ second, 16_000 ] ], true ], [ @bank.captured, @lesson.reload.unpaid_charge.paid? ]
      end
    end
  end

  test "one she hasn't approved is let go as before, and so is one on a card from abroad" do
    lesson
    first = start
    second = start
    assert_equal [ [ first, "released" ], [ second, "needs_action" ] ], payments
    @bank.approve(second, issuer_country: "MY")
    third = start
    assert_equal [ [ first, "released" ], [ second, "failed" ], [ third, "needs_action" ] ], payments
    assert_equal [ first, second ], @bank.released
  end

  test "when Airwallex can't be asked nothing is let go, and pressed once more what the bank approved is used" do
    [ -> { lesson }, -> { owed_lesson } ].each do |make|
      make.call
      first = start
      @bank.approve(first)
      @bank.down = true
      assert_raises(Payments::Unavailable) { start }
      assert_equal [ first, "needs_action" ], payments.last
      @bank.down = false
      assert_equal "nothing_to_approve", pressed_again.first
    end
    assert_empty @bank.released
  end

  test "an owed lesson whose approved money Airwallex won't take just now keeps its hold, and the next run of the job takes it" do
    owed = owed_lesson
    first = start
    @bank.approve(first)
    @bank.stub(:capture, ->(*) { raise Payments::Unavailable, "not now" }) { assert_raises(Payments::Unavailable) { start } }
    assert_equal [ [ [ first, "held" ] ], [], false ], [ payments, @bank.released, owed.reload.paid? ]
    travel 10.minutes
    [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
    assert_equal [ true, [ [ first, 8000 ] ], [ 7612 ] ], [ owed.reload.paid?, @bank.captured, earned ]
  end
end
