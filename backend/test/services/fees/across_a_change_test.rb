require "test_helper"

# A change to the fee reaches only what is booked from its start day (spec, "Changing the fee"; Joshua,
# 21 Dec 2026). The first fee is 3.6% + S$1, and 3.6% + S$0.50 + S$0.50 an hour on a package. From Tue 5 Jan
# 2027 it is 5% + S$2, and 5% + S$1 + S$0.75 an hour. On S$80 the coach receives S$76.12 at the first fee
# and S$74 at the new one; on a 10-hour package for S$955, S$915.12 and S$898.75.
class Fees::AcrossAChangeTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    travel_to t("2026-12-22 10:00")
    @new = Fee.create!(percent_hundredths: 500, flat_cents: 200, package_flat_cents: 100, package_hour_cents: 75,
                       starts_at: t("2027-01-05 00:00"))
  end

  def first = Fees.first
  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def tennis = sports(:tennis)
  def before = t("2027-01-04 21:00")
  def after = t("2027-01-05 09:00")

  # Sarah Koh's own one-hour lesson with Daniel at S$80, booked at this moment.
  def book(at, starts, **attributes)
    travel_to at
    create_confirmed(learner: :sarah_koh, starts_at: t(starts), ends_at: t(starts) + 1.hour, **attributes)
  end

  def hold(lesson) = Payments::PlaceHold.new(lesson, now: Time.current).call
  def earnings(lesson) = daniel.coach_earnings.where(lesson: lesson).order(:source).pluck(:source, :amount_cents)

  def charge_ended(at)
    travel_to t(at)
    CardChargesJob.perform_now
  end

  # --- lessons ---

  test "a lesson booked before the start day is charged later at the fee it was booked at; one booked after takes the new fee" do
    give_card(sarah)
    old = book(before, "2027-01-08 10:00")
    new = book(after, "2027-01-08 14:00")
    assert_equal [ first, @new ], [ old.fee, new.fee ]
    assert_equal [ 7612, 7400 ], [ old, new ].map { Coach::LessonMoney.for(_1, now: after)[:coach_receives_cents] }
    with_payments do |fake|
      [ old, new ].each { hold(_1) }
      charge_ended("2027-01-08 15:02")
      assert_equal [ 8000, 8000 ], fake.captured.map(&:last)
      assert_equal [ [ [ "lesson_charge", 7612 ] ], [ [ "lesson_charge", 7400 ] ] ], [ earnings(old), earnings(new) ]
    end
  end

  test "a lesson keeps its fee when it is moved, and a request made before is accepted after at the fee of the day it was asked for" do
    moved = book(before, "2027-01-08 10:00")
    travel_to before
    asked = create_request(learner: :priya, starts_at: t("2027-01-09 10:00"), ends_at: t("2027-01-09 11:00"), created_at: before)
    travel_to after
    moved.update!(starts_at: t("2027-01-20 10:00"), ends_at: t("2027-01-20 11:00"))
    Requests::AcceptBooking.new(daniel, asked, now: after).call
    assert_equal [ "confirmed", first, first ], [ asked.reload.status, asked.fee, moved.reload.fee ]
    assert_equal 7612, Lessons::Payment.new(asked, now: after).fee.coach_receives_cents(8000)
  end

  test "nothing gives a lesson, a class or a purchase another fee once it is saved" do
    lesson = book(before, "2027-01-08 10:00")
    travel_to after
    assert_raises(ActiveRecord::ReadonlyAttributeError) { lesson.update!(fee: @new) }
    assert_raises(ActiveRecord::ReadonlyAttributeError) { lesson.update!(fee_id: @new.id) }
    lesson.update_columns(location_name: "Kallang Tennis Centre")
    assert_equal first, Lesson.find(lesson.id).fee
    assert_raises(ActiveRecord::NotNullViolation) { Lesson.insert_all!([ lesson.attributes.except("id", "fee_id") ]) }
  end

  test "a late cancellation after the start day, of a lesson booked before it, is charged at the old fee" do
    give_card(sarah)
    late = book(before, "2027-01-05 20:00")
    with_payments do
      hold(late)
      travel_to after
      Lessons::CancelByStudent.new(sarah, late, scope: "this_lesson", now: after).call
      assert late.reload.cancellation.charged?
      Payments::Charge.new(late, now: after).call
      assert_equal [ [ "cancellation_charge", 7612 ] ], earnings(late)
    end
  end

  test "a weekly lesson booked before: the weeks made before the start day keep the old fee, the weeks made from it take the new one" do
    ravi = recurring_series(:ravi_mondays)
    travel_to before
    early = Series::Extend.new(ravi, now: before).call
    travel_to t("2027-01-05 03:17")
    late = Series::Extend.new(ravi, now: Time.current).call
    assert_equal [ t("2027-01-11 19:00"), t("2027-01-25 19:00") ], [ early.first.starts_at, early.last.starts_at ]
    assert_equal [ t("2027-02-01 19:00") ], late.map(&:starts_at)
    assert_equal [ [ first ], [ @new ] ], [ early.map(&:fee).uniq, late.map(&:fee) ]
    assert_equal [ 7612, 7400 ], [ early.last, late.first ].map { Coach::LessonMoney.for(_1, now: Time.current)[:coach_receives_cents] }
    # A week not made yet is worked out at the fee of the day its lesson will be made, 27 days before it.
    assert_equal [ first, @new, @new ], %w[2027-01-25 2027-02-01 2027-02-08].map { Series::Extend.fee_for(t("#{_1} 19:00")) }
  end

  test "a weekly lesson asked for before and accepted after: every lesson takes the new fee, as they are made when the coach accepts" do
    # Sarah Koh asks for Wednesdays at 7:00 pm from 13 Jan, on the evening before the start day.
    travel_to before
    asked = recurring_series(:sarah_koh_wednesdays).dup.tap { _1.update!(starts_on: Date.new(2027, 1, 13), created_at: Time.current) }
    assert_equal "waiting_for_coach", asked.status
    travel_to after
    lessons = Requests::AcceptSeries.new(daniel, asked, now: Time.current).call.lessons
    assert_equal t("2027-01-13 19:00"), lessons.first.starts_at
    assert_equal [ @new ], lessons.map(&:fee).uniq
    assert_equal 7400, Coach::LessonMoney.for(lessons.first, now: Time.current)[:coach_receives_cents]
  end

  # --- packages ---

  # Sarah buys Daniel's 10 hours of tennis for S$955 through Airwallex's form, at this moment.
  def buy(at, payout: "per_lesson", **package)
    travel_to at
    package = Package.create!({ coach_profile: daniel, sport: tennis, hours: 10, price_cents: 95_500, payout: payout }.merge(package))
    run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
    intent_id = run.start[:intent_id]
    Payments.gateway.approve(intent_id)
    run.finish(intent_id)
  end

  # A lesson of Sarah's that was taught and paid with her credit.
  def play(starts)
    lesson = book(t(starts) - 1.day, starts)
    travel_to lesson.ends_at
    lesson.update!(status: "completed")
    lesson
  end

  def package_earnings(purchase) = CoachEarning.where(package_purchase: purchase).order(:earned_at, :created_at).pluck(:source, :amount_cents)

  test "Paid per lesson: credit bought before the start day pays the coach at the old fee when it is used after; credit bought after pays at the new" do
    with_payments do
      old = buy(before)
      assert_equal [ first, 91_512, 9_151 ], [ old.fee, old.coach_cents, old.hour_cents ]
      play("2027-01-07 10:00")
      assert_equal [ [ "package_credit_used", 9_151 ] ], package_earnings(old)
      # The old credit is used up, then a package bought now: its hours pay at the new fee.
      (8..16).each { play("2027-01-#{format('%02d', _1)} 10:00") }
      assert_equal 91_512, CoachEarning.where(package_purchase: old).sum(:amount_cents)
      new = buy(t("2027-01-17 10:00"))
      assert_equal [ @new, 89_875, 8_987 ], [ new.fee, new.coach_cents, new.hour_cents ]
      play("2027-01-19 10:00")
      assert_equal [ [ "package_credit_used", 8_987 ] ], package_earnings(new)
    end
  end

  test "Paid upfront: the coach gets the price less the fee of the day it was bought" do
    with_payments do
      old = buy(before, payout: "upfront")
      new = buy(after, payout: "upfront")
      assert_equal [ [ [ "package_upfront", 91_512 ] ], [ [ "package_upfront", 89_875 ] ] ], [ package_earnings(old), package_earnings(new) ]
      play("2027-01-07 10:00")
      assert_equal 91_512 + 89_875, CoachEarning.where(package_purchase: [ old, new ]).sum(:amount_cents), "using the credit adds nothing"
    end
  end

  test "a package that renews by itself after the start day is a new purchase at the new fee; the first keeps its own" do
    give_card(sarah)
    travel_to before
    package = Package.create!(coach_profile: daniel, sport: tennis, hours: 10, price_cents: 95_500)
    with_payments do |fake|
      bought = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: before, auto_renew: true).call
      fake.captured.clear
      travel_to after
      [ "2027-01-06 09:00", "2027-01-07 09:00" ].each do |day|
        perform_enqueued_jobs(only: RenewPackageJob) { create_confirmed(learner: :sarah_koh, starts_at: t(day), ends_at: t(day) + 5.hours) }
      end
      renewal = bought.reload.renewal
      assert_equal [ "paid", 95_500, [ [ renewal.intent_id, 95_500 ] ] ], [ renewal.status, renewal.charged_cents, fake.captured ]
      assert_equal [ first, 91_512, @new, 89_875 ], [ bought.fee, bought.coach_cents, renewal.fee, renewal.coach_cents ]
    end
  end

  test "credit bought before that expires after the start day pays the coach what the old fee left" do
    with_payments do
      whole = buy(before, expiry_weeks: 4)
      travel_to t("2027-02-02 09:00")
      Packages::Earn.expired(now: Time.current)
      assert_equal [ [ "package_credit_expired", 91_512 ] ], package_earnings(whole)
    end
  end

  test "a package bought before is paid back after the start day at its own fee" do
    nina = users(:nina)
    StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
    with_payments do |fake|
      purchase = buy(t("2026-12-22 10:00"))
      %w[2026-12-27 2026-12-28 2026-12-29].each { play("#{_1} 13:00") }
      travel_to after
      Admin::CoachRemovals.remove(daniel, reason: "Stopped answering students", by: nina, now: Time.current)
      perform_enqueued_jobs(only: CardRefundsJob)
      # 7 unused hours of S$915.12: S$640.59. At the new fee it would be S$629.14.
      assert_equal [ 64_059 ], CardRefund.where(package_purchase: purchase).pluck(:amount_cents)
      assert_equal [ [ purchase.intent_id, 64_059 ] ], fake.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
      assert_equal 91_512, purchase.reload.paid_out_cents + purchase.paid_back_cents
    end
  end

  test "a package whose price the new fee passes can't be bought, linked or renewed until its coach sets a price; the coach is told" do
    travel_to before
    cheap = Package.create!(coach_profile: daniel, sport: tennis, hours: 2, price_cents: 200)
    link = PackageLink.create!(coach_profile: daniel, package: cheap)
    assert cheap.on_sale?
    travel_to after
    assert_equal [ 264, true, false ], [ Package.min_price_cents(2), cheap.reload.under_its_fee?, cheap.on_sale? ]
    line = Coach::Packages.new(daniel, now: after).call[:packages].find { _1[:id] == cheap.id }[:receive_line]
    assert_equal "HiCoach's fee on this package is now S$2.60 (5% + S$1 + S$0.75 an hour), more than its price, so students " \
                 "can't buy it. Set a price of S$2.64 or more.", line
    error = assert_raises(Requests::Refused) { PackageLinks::Create.new(daniel, { package_id: cheap.id, student: { new: true } }).call }
    assert_equal [ "package_price", "HiCoach's fee is now more than this package's price, so it can't be bought. Set a price of S$2.64 or more first." ],
                 [ error.code, error.message ]
    assert_not PackageLinks::Page.open?(link.reload)
    # The coach can still pause it, and a new price is checked against the fee in force.
    cheap.update!(status: "paused")
    assert_not cheap.update(price_cents: 263)
    cheap.update!(price_cents: 264, status: "active")
    assert cheap.on_sale?
  end

  # Sarah starts paying for Daniel's 2 hours at S$2 two minutes before the new fee starts. Its lowest price
  # is S$1.56 at the first fee and S$2.64 at the new one.
  def start_cheap
    travel_to t("2027-01-04 23:58")
    cheap = Package.create!(coach_profile: daniel, sport: tennis, hours: 2, price_cents: 200)
    link = PackageLink.create!(coach_profile: daniel, package: cheap)
    [ cheap, link, Packages::Buy.new(link, sarah, now: Time.current).start[:intent_id] ]
  end

  test "a package the student started paying for before midnight is bought when their bank approves after it, at the fee it was started at" do
    with_payments do |fake|
      cheap, link, intent_id = start_cheap
      travel_to t("2027-01-05 00:03")
      fake.approve(intent_id)
      assert_not cheap.reload.on_sale?, "the new fee passes its price, so nobody can start buying it now"

      purchase = Packages::Buy.new(link, sarah, now: Time.current).finish(intent_id)

      assert_equal [ "paid", first, 200 ], [ purchase.status, purchase.fee, purchase.charged_cents ]
      assert_equal [ [ intent_id, 200 ] ], fake.captured
      assert_equal 120, purchase.credit_batch.minutes
      # S$2 less the first fee on it: 8 cents, 50 cents, and 50 cents for each of the 2 hours.
      assert_equal 42, purchase.coach_cents
      # Nobody else can start after midnight: the link is bought, and the package is under the new fee.
      again = PackageLink.create!(coach_profile: daniel, package: cheap)
      error = assert_raises(Requests::Refused) { Packages::Buy.new(again, users(:lisa), now: Time.current).start }
      assert_equal "package_link_closed", error.code
    end
  end

  test "the same purchase is still refused for every other reason a link closes" do
    with_payments do |fake|
      cheap, link, intent_id = start_cheap
      travel_to t("2027-01-05 00:03")
      cheap.update!(status: "paused")
      fake.approve(intent_id)

      error = assert_raises(Requests::Refused) { Packages::Buy.new(link, sarah, now: Time.current).finish(intent_id) }

      assert_equal "package_link_closed", error.code
      assert_equal [ [ intent_id ], [] ], [ fake.released, fake.captured ]
      assert_empty CreditBatch.where(package_purchase: PackagePurchase.where(package_link: link))
    end
  end

  # --- the lowest card payment, rates and promo codes ---

  test "the lowest card payment and the lowest rate follow the fee in force; a lesson keeps the lowest payment of its own fee" do
    travel_to before
    assert_equal [ 104, 104 ], [ Fees.now.minimum_charge_cents, CoachSport.rate_range.min ]
    nearly = PromoCode.create!(code: "NEARLY", coach_profile: daniel, percent_off: 99)
    old = book(before, "2027-01-08 10:00", promo_code: nearly)
    new = book(after, "2027-01-08 14:00", promo_code: nearly)
    assert_equal [ 211, 211 ], [ Fees.now.minimum_charge_cents, CoachSport.rate_range.min ]
    # 99% off S$80 leaves S$0.80, raised to the lowest card payment of the lesson's own fee.
    assert_equal [ 104, 211 ], [ old, new ].map { Lessons::Payment.new(_1, now: after).card_cents }
    assert_includes Copy.refusal("invalid_rate"), "S$2.11"

    rate = CoachSport.create!(coach_profile: coach_profiles(:mei), sport: Sport.create!(name: "Padel"), hourly_rate_cents: 211)
    assert_not rate.update(hourly_rate_cents: 210)
    travel_to before
    assert rate.update(hourly_rate_cents: 150)
    travel_to after
    assert rate.reload.valid?, "a rate set before the change stays as it is"
    advice = Coach::PriceAdvice.rate(8000)
    assert_equal "For a 1-hour lesson you receive S$74 after HiCoach's S$6 fee (5% + S$2).", advice[:receive_line]
  end

  test "a coach's own promo code: the fee is on the price after the code, at the lesson's own fee" do
    give_card(sarah)
    own = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50)
    old = book(before, "2027-01-08 10:00", promo_code: own)
    new = book(after, "2027-01-08 14:00", promo_code: own)
    with_payments do
      [ old, new ].each { hold(_1) }
      charge_ended("2027-01-08 15:02")
      # S$40 less 3.6% and S$1; S$40 less 5% and S$2.
      assert_equal [ [ [ "lesson_charge", 3756 ] ], [ [ "lesson_charge", 3600 ] ] ], [ earnings(old), earnings(new) ]
    end
  end

  test "HiCoach's own promo code: HiCoach pays the coach up to what the full price brings at the lesson's own fee" do
    give_card(sarah)
    half = PromoCode.create!(code: "HALF50", percent_off: 50)
    old = book(before, "2027-01-08 10:00", promo_code: half)
    new = book(after, "2027-01-08 14:00", promo_code: half)
    assert_equal [ 3856, 3800 ], [ old, new ].map { Lessons::Payment.new(_1, now: after).hicoach_pays_cents }
    with_payments do
      [ old, new ].each { hold(_1) }
      charge_ended("2027-01-08 15:02")
      assert_equal [ [ [ "lesson_charge", 3756 ], [ "promo_code", 3856 ] ], [ [ "lesson_charge", 3600 ], [ "promo_code", 3800 ] ] ],
                   [ earnings(old), earnings(new) ]
    end
  end

  # --- what the coach reads afterwards ---

  test "the income statement adds up each lesson's own fee across the change" do
    coach = coach_profiles(:new_coach)
    give_card(sarah)
    old = book(before, "2027-01-08 10:00", coach_profile: coach)
    new = book(after, "2027-01-08 14:00", coach_profile: coach)
    with_payments do
      [ old, new ].each { hold(_1) }
      charge_ended("2027-01-08 15:02")
    end
    january = Coach::IncomeStatement.new(coach, year: "2027", now: t("2027-01-20 10:00")).months.first
    # S$160 paid; S$3.88 and S$6 of fees; S$76.12 and S$74 received.
    assert_equal [ 16_000, 988, 15_012 ], [ january.paid, january.fee, january.received ]
  end

  test "a group class has the fee of the day it was made, for every place in it" do
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: tennis) { _1.hourly_rate_cents = 8000 }
    travel_to before
    made = GroupClass.create!(coach_profile: daniel, sport: tennis, starts_at: t("2027-01-12 18:30"), ends_at: t("2027-01-12 20:00"),
                              location_name: "Kallang Tennis Centre", capacity: 2, rates: { "1" => 8000, "2" => 6000 })
    travel_to after
    place = GroupClassPlace.create!(group_class: made, learner: learners(:marcus), payer: users(:marcus))
    later = GroupClass.create!(coach_profile: daniel, sport: tennis, starts_at: t("2027-01-13 18:30"), ends_at: t("2027-01-13 20:00"),
                               location_name: "Kallang Tennis Centre", capacity: 2, rates: { "1" => 8000, "2" => 6000 })
    assert_equal [ first, first, @new ], [ made.fee, place.fee, later.fee ]
  end
end
