require "test_helper"

class Coach::StudentEarningsTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def earnings(earned_at: nil) = Coach::StudentEarnings.new(coach).by_learner(earned_at: earned_at)

  def chloe_lesson(starts_at)
    create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour, status: "completed")
  end

  def earn(lesson, cents, at, source: "lesson_charge")
    CoachEarning.create!(coach_profile: coach, lesson: lesson, amount_cents: cents, source: source, earned_at: at)
  end

  test "lesson money counts for the lesson's learner, all time" do
    before = earnings.fetch(learners(:chloe).id, 0)
    earn(chloe_lesson("2026-10-03 10:00"), 7_628, t("2026-10-03 11:00"))
    earn(chloe_lesson("2026-11-07 10:00"), 7_628, t("2026-11-07 11:00"))
    assert_equal before + 2 * 7_628, earnings[learners(:chloe).id]
  end

  test "a range keeps only that month" do
    month = t("2026-10-01 00:00")...t("2026-11-01 00:00")
    earn(chloe_lesson("2026-10-03 10:00"), 7_628, t("2026-10-03 11:00"))
    earn(chloe_lesson("2026-11-07 10:00"), 5_000, t("2026-11-07 11:00"))
    # The sample data has October earnings of its own (Alex's lessons), so only Chloe's figure is checked.
    assert_equal 7_628, earnings(earned_at: month)[learners(:chloe).id]
  end

  test "upfront package money counts for the student the link was for" do
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "upfront")
    link = PackageLink.create!(coach_profile: coach, package: package, payer: users(:lisa), learner: learners(:chloe))
    purchase = PackagePurchase.create!(package: package, package_link: link, coach_profile: coach, sport: sports(:tennis), payer: users(:lisa),
                                       hours: 10, price_cents: 95_500, expiry_weeks: 52, payout: "upfront")
    before = earnings.fetch(learners(:chloe).id, 0)
    Packages::Buy.grant(purchase, charged_cents: 95_500, now: now - 1.hour)
    assert_equal before + 91_512, earnings[learners(:chloe).id]
  end

  test "a chargeback takes its amount off" do
    lesson = chloe_lesson("2026-11-07 10:00")
    earn(lesson, 7_628, t("2026-11-07 11:00"))
    before = earnings.fetch(learners(:chloe).id, 0)
    earn(lesson, -8_000, t("2026-11-20 11:00"), source: "chargeback")
    assert_equal before - 8_000, earnings[learners(:chloe).id]
  end

  test "another coach's earnings are not counted" do
    before = earnings
    mei_lesson = lessons(:mei_nina_completed)
    CoachEarning.create!(coach_profile: coach_profiles(:mei), lesson: mei_lesson, amount_cents: 9_999, source: "lesson_charge", earned_at: now)
    assert_equal before, earnings
  end
end
