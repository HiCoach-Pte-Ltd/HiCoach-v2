require "test_helper"

class PaymentsChargeTest < ActiveSupport::TestCase
  def booked_at = t("2026-12-12 08:45")
  def ended_at = t("2026-12-15 11:02")
  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)

  # Sarah Koh's own one-hour lesson with Daniel at S$80, Tue 15 Dec 10:00 to 11:00.
  def lesson(**attributes)
    create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), **attributes)
  end

  def hold(lesson) = Payments::PlaceHold.new(lesson, now: booked_at).call
  def charge(lesson, at: ended_at) = Payments::Charge.new(lesson, now: at).call

  test "the hold is charged and the coach earns the charge less HiCoach's fee" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      held = hold(ended)
      assert_difference -> { daniel.coach_earnings.count }, 1 do
        payment = charge(ended)
        assert_equal held, payment
        assert_equal [ "charged", 8000, ended_at ], [ payment.status, payment.charged_cents, payment.settled_at ]
      end
      assert_equal [ [ held.intent_id, 8000 ] ], fake.captured
      earning = daniel.coach_earnings.find_by!(lesson: ended)
      # S$80 less 3.6% (S$2.88) and S$1.
      assert_equal [ 7612, "lesson_charge", ended_at ], [ earning.amount_cents, earning.source, earning.earned_at ]
    end
  end

  # Spec, "Promo codes": the coach bears their own code, and the fee is worked out on the price after it.
  test "a lesson with the coach's promo code is held and charged at the price after the code" do
    give_card(sarah)
    ended = lesson(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50))
    with_payments do |fake|
      held = hold(ended)
      assert_equal 4000, held.amount_cents
      charge(ended)
      assert_equal [ [ held.intent_id, 4000 ] ], fake.captured
      # S$40 less 3.6% (S$1.44) and S$1.
      assert_equal 3756, daniel.coach_earnings.find_by!(lesson: ended).amount_cents
    end
  end

  test "charging twice takes the money once" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      hold(ended)
      charge(ended)
      assert_no_difference -> { CoachEarning.count } do
        assert_nil charge(ended, at: ended_at + 5.minutes)
      end
      assert_equal 1, fake.captured.size
      assert_equal 1, CardPayment.count
    end
  end

  test "the earning is pending in the wallet until 48 hours after the lesson's end" do
    give_card(sarah)
    ended = lesson
    with_payments do
      hold(ended)
      charge(ended)
    end
    before = Coach::Wallet.new(daniel, now: t("2026-12-17 10:59")).call
    after = Coach::Wallet.new(daniel, now: t("2026-12-17 11:00")).call
    assert_equal 7612, after[:available_cents] - before[:available_cents]
    assert_equal 7612, before[:pending_cents] - after[:pending_cents]
  end

  test "credits reserved for part of the lesson leave the rest to charge" do
    give_card(sarah)
    ended = lesson(reserved_credit_minutes: 30)
    with_payments do |fake|
      hold(ended)
      assert_equal 4000, charge(ended).charged_cents
      assert_equal [ 4000 ], fake.captured.map(&:last)
      # S$40 less 3.6% (S$1.44) and S$1.
      assert_equal 3756, daniel.coach_earnings.find_by!(lesson: ended).amount_cents
    end
  end

  test "a lesson with no hold is held and charged at its end" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      payment = charge(ended)
      assert_equal [ "charged", 8000 ], [ payment.status, payment.charged_cents ]
      assert_equal 1, fake.captured.size
      assert_equal 7612, daniel.coach_earnings.find_by!(lesson: ended).amount_cents
    end
  end

  test "nothing is taken when credits cover the lesson, or the payer never saved a card" do
    with_payments do |fake|
      assert_no_difference -> { CoachEarning.count } do
        assert_nil charge(lesson(reserved_credit_minutes: 60))
        assert_nil charge(lesson(starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00")))
      end
      assert_empty fake.captured
      assert_equal 0, CardPayment.count
    end
  end

  test "a card declined at the lesson's end leaves a failed payment and no earning" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      assert_no_difference -> { CoachEarning.count } do
        assert_equal "failed", charge(ended).status
      end
      assert_empty fake.captured
    end
  end

  test "a charged cancellation earns a cancellation charge" do
    give_card(sarah)
    cancelled = lesson
    with_payments do
      hold(cancelled)
      at = t("2026-12-15 08:30")
      Cancellation.create!(lesson: cancelled, reason: "student", inside_window: true, cancelled_at: at)
      cancelled.update!(status: "cancelled")
      assert_equal "charged", charge(cancelled, at: at).status
      earning = daniel.coach_earnings.find_by!(lesson: cancelled)
      assert_equal [ 7612, "cancellation_charge", at ], [ earning.amount_cents, earning.source, earning.earned_at ]
    end
  end

  test "when Airwallex can't be reached nothing is recorded, and the next try charges" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      held = hold(ended)
      fake.down = true
      assert_no_difference -> { CoachEarning.count } do
        assert_raises(Payments::Unavailable) { charge(ended) }
      end
      assert_equal "held", held.reload.status

      fake.down = false
      assert_equal "charged", charge(ended, at: ended_at + 5.minutes).status
      assert_equal 1, CoachEarning.where(lesson: ended).count
    end
  end

  # Two requests for the same money at once (Pay now tapped twice, or tapped as CardChargesJob runs): the
  # other one runs to its end at the moment this one goes to place its hold, which is after this one read
  # that nothing was charged yet. holder: Payments::PlaceHold for a lesson, Payments::ClassHold for a place.
  def overlapping(holder, other)
    real = holder.method(:new)
    first_then_real = lambda do |*args, **options|
      other, running = nil, other
      running&.call
      real.call(*args, **options)
    end
    holder.stub(:new, first_then_real) { yield }
  end

  test "two charges of one lesson that overlap take the money once, and both answer with that charge" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      first = nil
      second = overlapping(Payments::PlaceHold, -> { first = charge(Lesson.find(ended.id)) }) { charge(ended) }

      assert_equal [ [ first.intent_id, 8000 ] ], fake.captured
      assert_equal "charged", first.status
      assert_equal first, second
      # The hold the second one placed is let go, at Airwallex too.
      assert_equal %w[charged released], ended.card_payments.pluck(:status).sort
      assert_equal ended.card_payments.where(status: "released").pluck(:intent_id), fake.released
      assert_equal [ 7612 ], CoachEarning.where(lesson: ended).pluck(:amount_cents)
    end
  end

  test "two Pay nows for one unpaid lesson that overlap take the money once" do
    give_card(sarah)
    ended = lesson(status: "completed")
    owed = UnpaidCharge.create!(lesson: ended, payer: sarah, amount_cents: 8000, reason: "issuer_declined")
    with_payments do |fake|
      overlapping(Payments::PlaceHold, -> { Payments::Unpaid.settle(UnpaidCharge.find(owed.id), now: ended_at) }) do
        assert_predicate Payments::Unpaid.settle(owed, now: ended_at), :paid?
      end

      assert_equal 1, fake.captured.size
      assert_equal %w[charged released], ended.card_payments.pluck(:status).sort
      assert_equal 1, fake.released.size
      assert_equal [ 7612 ], CoachEarning.where(lesson: ended).pluck(:amount_cents)
    end
  end

  # Chloe's place in a class on Thu 10 Dec, which Lisa pays for and still owes S$60 for. Returns the UnpaidCharge.
  def owed_place
    lisa = users(:lisa)
    give_card(lisa)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-10T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: t("2026-12-08 08:45")).call
    place = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    UnpaidCharge.create!(group_class_place: place, payer: lisa, amount_cents: 6000, reason: "issuer_declined")
  end

  # The charge itself marks what was owed as paid, in the step that records the money and the earning, so
  # nothing between them can leave a lesson both charged and owing. (That it reads "covered" under the
  # charge's lock, against staff covering it in the same instant, can't be shown on one connection.)
  test "charging a lesson or a class place that is owed for marks it paid in the same step" do
    give_card(sarah)
    ended = lesson(status: "completed")
    owed = UnpaidCharge.create!(lesson: ended, payer: sarah, amount_cents: 8000, reason: "issuer_declined")
    place_owed = owed_place
    with_payments do
      assert_equal "charged", charge(ended).status
      assert_equal ended_at, owed.reload.paid_at
      assert_not UnpaidCharge.owing_by?(sarah)
      assert_equal [ 7612 ], CoachEarning.where(lesson: ended).pluck(:amount_cents)

      assert_equal "charged", Payments::Charge.for(place_owed.group_class_place, now: ended_at).call.status
      assert_equal ended_at, place_owed.reload.paid_at
      assert_equal 1, CoachEarning.where(group_class_place: place_owed.group_class_place).count
    end
  end

  test "two Pay nows for one unpaid place in a class that overlap take the money once" do
    owed = owed_place
    place = owed.group_class_place
    with_payments do |fake|
      overlapping(Payments::ClassHold, -> { Payments::Unpaid.settle(UnpaidCharge.find(owed.id), now: ended_at) }) do
        assert_predicate Payments::Unpaid.settle(owed, now: ended_at), :paid?
      end

      assert_equal 1, fake.captured.size
      assert_equal 6000, fake.captured.first.last
      assert_equal %w[charged released], place.card_payments.pluck(:status).sort
      assert_equal 1, fake.released.size
      assert_equal 1, CoachEarning.where(group_class_place: place).count
    end
  end
end
