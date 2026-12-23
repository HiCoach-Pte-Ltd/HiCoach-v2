require "test_helper"

# A weekly lesson booked in time with credit that has passed its last day since. A holiday cancels it, and the lesson
# comes back when the holiday is removed: it keeps the credit it had, so nobody pays for it a second time.
class CreditsBookedAgainTest < ActiveSupport::TestCase
  setup do
    @fake = Payments::Fake.new
    Payments.gateway = @fake
    # 3 hours for S$240: the fee is S$8.64 + S$0.50 + S$1.50, so S$229.36 is the coach's, S$76.45 an hour and 1 cent over.
    travel_to t("2026-11-02 10:00")
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 3, price_cents: 24_000, payout: "per_lesson", expiry_weeks: 4)
    run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), lisa, now: Time.current)
    intent_id = run.start[:intent_id]
    @fake.approve(intent_id)
    give_card(lisa)
    @purchase = run.finish(intent_id) && PackagePurchase.find_by!(intent_id: intent_id)
    @lesson = lessons(:chloe_today).recurring_series.lessons.where("starts_at > ?", t("2026-12-14 00:00")).order(:starts_at).first
    @purchase.credit_batch.credit_uses.create!(lesson: @lesson, minutes: 60, status: "reserved")
    @lesson.update!(reserved_credit_minutes: 60)
    travel_to t("2026-12-12 08:45")
  end
  teardown { Payments.gateway = nil }

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def day = @lesson.starts_at.in_time_zone.to_date
  def card(lesson = Lesson.find(@lesson.id)) = Lessons::Payment.new(lesson, now: Time.current).card_cents
  def earned = CoachEarning.where(package_purchase: @purchase).order(:earned_at, :source).pluck(:source, :amount_cents)

  def holiday = Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call
  def holiday_off = Holidays::Change.new(CoachHoliday.find_by!(coach_profile: daniel, starts_on: day), now: Time.current).call

  # Everything that runs by itself, twice, up to the lesson's end.
  def ends
    [ @lesson.starts_at - 6.days, @lesson.starts_at - 1.day, @lesson.ends_at + 1.minute ].each do |time|
      travel_to [ time, Time.current ].max
      2.times { [ CardHoldsJob, CardChargesJob, PackageCreditsJob ].each(&:perform_now) }
    end
  end

  test "a holiday set and removed: the card isn't charged and the coach is paid once" do
    assert_equal 0, card
    holiday
    assert_equal "cancelled", @lesson.reload.status
    travel 1.hour
    holiday_off
    assert_equal [ "confirmed", 60, 0 ], [ @lesson.reload.status, @lesson.reserved_credit_minutes, card ]
    ends
    assert_equal "completed", @lesson.reload.status
    assert_empty CardPayment.where(lesson: @lesson)
    assert_equal [ [ "package_credit_expired", 15_290 ], [ "package_credit_used", 7_646 ] ], earned.sort
  end

  test "the same when the coach was paid for the hour as expired in between: not a second time" do
    holiday
    PackageCreditsJob.perform_now
    assert_equal 22_936, earned.sum(&:last)
    travel 1.hour
    holiday_off
    assert_equal 0, card
    ends
    assert_equal [ [ "package_credit_expired", 22_936 ] ], earned
    assert_empty CardPayment.where(lesson: @lesson)
  end

  test "in between, with another booked hour of the package: each hour is paid for once" do
    other = create_confirmed(learner: :chloe, starts_at: t("2026-12-28 13:00"), ends_at: t("2026-12-28 14:00"), payer: lisa)
    CreditUse.where(lesson: other).destroy_all
    @purchase.credit_batch.credit_uses.create!(lesson: other, minutes: 60, status: "reserved")
    other.update_columns(reserved_credit_minutes: 60)
    holiday
    PackageCreditsJob.perform_now
    assert_equal 15_290, earned.sum(&:last)
    travel 1.hour
    holiday_off
    ends
    assert_equal 15_290, earned.sum(&:last)
    travel_to other.ends_at + 1.minute
    2.times { [ CardChargesJob, PackageCreditsJob ].each(&:perform_now) }
    assert_equal 22_936, earned.sum(&:last)
    assert_empty CardPayment.where(lesson: [ @lesson, other ])
  end

  test "the student's own holiday, removed: the same" do
    StudentHolidays::Set.new(lisa, learners: [ learners(:chloe) ], starts_on: day, ends_on: day, now: Time.current).call
    assert_equal "cancelled", @lesson.reload.status
    StudentHolidays::Change.new(StudentHoliday.find_by!(learner: learners(:chloe), starts_on: day), by: lisa, now: Time.current).call
    assert_equal [ "confirmed", 60, 0 ], [ @lesson.reload.status, @lesson.reserved_credit_minutes, card ]
  end

  test "credit that went back to the card in the meantime doesn't come back to the lesson" do
    holiday
    batch = @purchase.credit_batch.reload
    batch.update!(paid_back_minutes: 180)
    travel 1.hour
    holiday_off
    assert_equal [ 0, 8000 ], [ @lesson.reload.reserved_credit_minutes, card ]
  end
end
