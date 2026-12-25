require "test_helper"

# D120: what a coach reads about their own money before cancelling for the weather, against what is then paid. Sarah has
# an hour with Daniel on Tue 15 Dec 2026, 10:00 am, at S$80; at 9:00 am it rains.
class WeatherPaysCoachTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def now = t("2026-12-15 09:00")

  def lesson(ends: "11:00", **attributes)
    @lesson ||= create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 #{ends}"), **attributes)
  end

  def said
    outcome = Coach::CancellationPreview.new(daniel, Lesson.find(lesson.id), reason: "weather", scope: "this_lesson", now: now).call[:outcome]
    outcome.grep(/pays you nothing later/).tap { assert_operator _1.size, :<=, 1 }.first
  end

  # What cancelling it brings the coach, once the jobs that take the money have run.
  def earned
    before = CoachEarning.where(coach_profile: daniel).sum(:amount_cents)
    travel_to(now) { perform_enqueued_jobs { Lessons::CancelByCoach.new(daniel, lesson.reload, reason: "weather", scope: "this_lesson", now: now, note: nil).call } }
    travel_to(now + 10.minutes) { perform_enqueued_jobs { CardChargesJob.perform_now } }
    CoachEarning.where(coach_profile: daniel).sum(:amount_cents) - before
  end

  def buy(hours: 10, payout: "per_lesson")
    deal = { coach_profile: daniel, sport: sports(:tennis), hours: hours, price_cents: hours * 7_500, payout: payout, expiry_weeks: 52 }
    purchase = PackagePurchase.create!(package: Package.create!(deal), payer: sarah, **deal)
    Packages::Buy.grant(purchase, charged_cents: purchase.price_cents, now: now - 1.day)
  end

  setup do
    travel_to now
    give_card(sarah)
  end

  test "by card: the amount, and that the hour given back pays nothing" do
    with_payments do
      lesson
      assert_equal "You earn S$76.12 for this lesson. The hour Sarah gets back pays you nothing later.", said
      assert_equal 7_612, earned
    end
  end

  test "a lesson of an hour and a half gives back its length" do
    with_payments do
      lesson(ends: "11:30")
      assert_match(/\AYou earn S\$[\d.]+ for this lesson\. The 1 h 30 min Sarah gets back pays you nothing later\.\z/, said)
      amount = said[/S\$([\d.]+)/, 1].delete(".").to_i
      assert_equal amount, earned
    end
  end

  test "a distance charge is in it only when it is charged without the trip" do
    with_payments do
      lesson(surcharge_cents: 1_000, surcharge_when_no_trip: true)
      with = said[/S\$([\d.]+)/, 1].delete(".").to_i
      assert_operator with, :>, 7_612
      assert_equal with, earned
    end
  end

  test "with no card saved the money comes once it is paid" do
    PaymentCard.where(user: sarah).delete_all
    with_payments do
      lesson
      assert_equal "You earn S$76.12 for this lesson once it is paid. The hour Sarah gets back pays you nothing later.", said
    end
  end

  test "with credit from a package paid per lesson, the credit pays" do
    with_payments do
      buy
      lesson
      assert_equal "You earn what the credit used for this lesson is worth. The hour Sarah gets back pays you nothing later.", said
      assert_operator earned, :>, 0
    end
  end

  test "credit paid upfront, or given back for an earlier lesson, adds nothing more" do
    with_payments do
      buy(payout: "upfront")
      lesson
      assert_equal "The credit used for this lesson adds nothing more to your wallet. The hour Sarah gets back pays you nothing later.", said
      assert_equal 0, earned
    end
  end

  test "part credit and part card says both" do
    with_payments do
      buy(hours: 2)
      lesson(ends: "12:30")
      line = said
      assert_match(/\AYou earn S\$[\d.]+ for this lesson, and what the credit used for it is worth\. The 2 h 30 min Sarah/, line)
      assert_operator earned, :>, line[/S\$([\d.]+)/, 1].delete(".").to_i
    end
  end

  test "nothing about it for a free lesson, one paid in the old app, or while payments are off" do
    lesson
    assert_nil said
    with_payments do
      lesson.update!(paid_in_old_app: true)
      assert_nil said
      lesson.update!(paid_in_old_app: false, rate_cents: 0)
      assert_nil said
    end
  end
end
