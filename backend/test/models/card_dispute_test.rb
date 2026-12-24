require "test_helper"

# of_coach asks the database for what coach_profile answers for one dispute: a removed coach's payout waits for these
# (Coach::RemovedPayout), so each thing a dispute can be of is here.
class CardDisputeTest < ActiveSupport::TestCase
  def daniel = coach_profiles(:daniel)
  def mei = coach_profiles(:mei)
  def lisa = users(:lisa)

  def dispute(of)
    CardDispute.create!(**of, airwallex_id: "dst_#{SecureRandom.hex(4)}", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000, opened_at: Time.current)
  end

  def payment(**of)
    CardPayment.create!(**of, payer: lisa, payment_card: @card ||= give_card(lisa), status: "charged", amount_cents: 8000, charged_cents: 8000, intent_id: "int_#{SecureRandom.hex(4)}")
  end

  test "of_coach finds a coach's disputes of a lesson, a class place, a package and a month, and no other coach's" do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    form = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang", capacity: 2,
             rates: (1..2).map { { students: _1, hourly_rate_cents: 6000 } } }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(form), now: Time.current).call
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 70_000)
    daniels = [
      { card_payment: payment(lesson: lessons(:priya_done)) },
      { card_payment: payment(group_class_place: group_class.places.create!(learner: learners(:chloe), payer: lisa)) },
      { package_purchase: PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: lisa, hours: 10, price_cents: 70_000,
                                                  expiry_weeks: 52, payout: "per_lesson", status: "paid") },
      { class_month: ClassMonth.create!(group_class_series: group_class.group_class_series, learner: learners(:chloe), payer: lisa,
                                        month: Date.new(2026, 12, 1), value_cents: 10_800, amount_cents: 10_800, status: "paid") }
    ].map { dispute(_1) }
    meis = dispute(card_payment: payment(lesson: lessons(:mei_nina_completed)))

    assert_equal [ daniel ], daniels.map(&:coach_profile).uniq
    assert_equal daniels.map(&:id).sort, CardDispute.of_coach(daniel).pluck(:id).sort
    assert_equal [ meis ], CardDispute.of_coach(mei).to_a
  end

  test "a refund of HiCoach's own that failed is stood in for only until it goes through after all" do
    paid = payment(lesson: lessons(:priya_done))
    own = CardRefund.create!(card_payment: paid, amount_cents: 3000, status: "failed")
    standing = dispute(card_payment: paid)
    standing.update!(refunded_cents: 8000, stood_in_cents: 3000)
    assert_equal [ 3000, 5000 ], [ standing.stands_in_cents, standing.newly_refunded_cents ]

    own.update!(status: "done", airwallex_id: "rfd_1")
    standing = CardDispute.find(standing.id)
    assert_equal [ 0, 8000 ], [ standing.stands_in_cents, standing.newly_refunded_cents ]
  end
end
