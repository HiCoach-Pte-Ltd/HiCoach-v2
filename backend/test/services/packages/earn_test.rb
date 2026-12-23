require "test_helper"

# The coach's money for a package a student bought (spec, "Package money", "Rounding a credit's
# value" and "Expired credits on a 'Paid per lesson' package"). Sarah Koh buys Daniel's package of
# 10 hours of tennis for S$955 on Tue 1 Dec 2026: the fee is S$39.88, leaving S$915.12.
module Packages
  class EarnTest < ActiveSupport::TestCase
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def tennis = sports(:tennis)

    def buy(hours: 10, price_cents: 95_500, payout: "per_lesson", expiry_weeks: 52, charged_cents: price_cents)
      package = Package.create!(coach_profile: daniel, sport: tennis, hours: hours, price_cents: price_cents, payout: payout,
                                expiry_weeks: expiry_weeks)
      purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: tennis, payer: sarah, hours: hours,
                                         price_cents: price_cents, expiry_weeks: expiry_weeks, payout: payout)
      travel_to t("2026-12-01 10:00")
      Buy.grant(purchase, charged_cents: charged_cents, now: Time.current)
    end

    # A lesson of Sarah's paid with her credit, booked the day before it unless said.
    def book(from, minutes: 60, at: nil)
      travel_to(at ? t(at) : t(from) - 1.day)
      create_confirmed(learner: :sarah_koh, starts_at: t(from), ends_at: t(from) + minutes.minutes)
    end

    def finish(lesson)
      travel_to lesson.ends_at
      lesson.update!(status: "completed")
      lesson
    end

    def play(from, minutes: 60) = finish(book(from, minutes: minutes))

    def earnings(purchase) = CoachEarning.where(package_purchase: purchase).order(:earned_at, :created_at)

    test "each hour used pays the money divided by the hours, rounded down, and the last pays what is left" do
      purchase = buy
      assert_equal [ 91_512, 9_151 ], [ purchase.coach_cents, purchase.hour_cents ]
      assert_empty earnings(purchase)

      (14..22).each { play("2026-12-#{_1} 10:00") }
      assert_equal [ 9_151 ] * 9, earnings(purchase).pluck(:amount_cents)
      assert_not purchase.reload.settled?

      play("2026-12-23 10:00")
      made = earnings(purchase).to_a
      assert_equal [ 9_151 ] * 9 + [ 9_153 ], made.map(&:amount_cents)
      assert_equal 91_512, made.sum(&:amount_cents)
      assert_equal [ "package_credit_used" ], made.map(&:source).uniq
      assert_equal [ t("2026-12-23 11:00"), t("2026-12-23 10:00") ], [ made.last.earned_at, made.last.lesson.starts_at ]
      assert_equal [ 91_512, 600, 0, t("2026-12-23 11:00") ],
                   purchase.reload.attributes.values_at("paid_out_cents", "earned_minutes", "expired_minutes", "settled_at")
    end

    test "a lesson that two packages pay for is one row in the wallet, with the sum" do
      first = buy(hours: 2, price_cents: 18_000, expiry_weeks: 40)
      second = buy(hours: 3, price_cents: 27_000)
      play("2026-12-14 10:00", minutes: 90)
      play("2026-12-15 10:00")

      parts = [ first, second ].map { |purchase| earnings(purchase).last.amount_cents }
      assert_equal 3, daniel.coach_earnings.where(source: "package_credit_used").count
      rows = Coach::Wallet.new(daniel, now: Time.current).call[:earnings].select { _1[:title] == "Lesson with Sarah Koh, from a package" }
      assert_equal [ [ parts.sum, "2026-12-15" ], [ earnings(first).first.amount_cents, "2026-12-14" ] ], rows.map { _1.values_at(:amount_cents, :dated_on) }
    end

    test "part of an hour pays that part, and the use that finishes the package pays whatever is left" do
      purchase = buy
      (14..19).each { play("2026-12-#{_1} 10:00", minutes: 90) }
      assert_equal [ 13_726 ] * 6, earnings(purchase).pluck(:amount_cents)

      play("2026-12-20 10:00")
      assert_equal 9_156, earnings(purchase).last.amount_cents
      assert_equal 91_512, earnings(purchase).sum(:amount_cents)
      assert purchase.reload.settled?
    end

    test "money for a lesson is pending for that lesson's 48 hours, like a lesson charge" do
      purchase = buy
      play("2026-12-14 10:00")
      earning = earnings(purchase).sole

      assert_includes Coach::Wallet.pending_earnings(daniel, t("2026-12-16 10:59")), earning
      assert_includes Coach::Wallet.available_earnings(daniel, t("2026-12-16 11:00")), earning
    end

    test "a booked lesson pays nothing until it ends, and a free cancellation pays nothing" do
      purchase = buy
      lesson = book("2026-12-14 10:00")
      assert_equal 60, lesson.reload.reserved_credit_minutes
      assert_empty earnings(purchase)

      lesson.update!(status: "declined")
      assert_empty earnings(purchase)
      assert_equal 0, purchase.reload.earned_minutes
    end

    test "Paid upfront: all of it is in the wallet when the student pays, available at once, and using the credit adds nothing" do
      purchase = buy(payout: "upfront")
      earning = earnings(purchase).sole
      assert_equal [ "package_upfront", 91_512, nil, t("2026-12-01 10:00") ],
                   [ earning.source, earning.amount_cents, earning.lesson_id, earning.earned_at ]
      assert_includes Coach::Wallet.available_earnings(daniel, t("2026-12-01 10:00")), earning
      assert_equal [ 91_512, t("2026-12-01 10:00") ], [ purchase.paid_out_cents, purchase.settled_at ]

      play("2026-12-14 10:00")
      assert_equal 1, earnings(purchase).count
    end

    test "credit that expires unused pays the coach the money still held for it, the day after its last day" do
      purchase = buy(expiry_weeks: 4)
      assert_equal Date.new(2026, 12, 29), purchase.credit_batch.expires_on
      (14..16).each { play("2026-12-#{_1} 10:00") }
      # Booked while the credit could still be used, for a lesson after its last day: it stays reserved.
      later = book("2027-01-05 10:00", at: "2026-12-28 10:00")
      assert_equal 60, later.reload.reserved_credit_minutes

      Earn.expired(now: t("2026-12-29 23:30"))
      assert_equal 3, earnings(purchase).count

      travel_to t("2026-12-30 00:30")
      Earn.expired(now: Time.current)
      Earn.expired(now: Time.current)
      expired = earnings(purchase).last
      assert_equal [ "package_credit_expired", 54_906, nil ], [ expired.source, expired.amount_cents, expired.lesson_id ]
      assert_equal 4, earnings(purchase).count
      assert_equal [ 82_359, 540, 360, nil ], purchase.reload.attributes.values_at("paid_out_cents", "earned_minutes", "expired_minutes", "settled_at")

      finish(later)
      assert_equal 9_153, earnings(purchase).last.amount_cents
      assert_equal 91_512, earnings(purchase).sum(:amount_cents)
      assert purchase.reload.settled?
    end

    test "credit nobody used pays all of it once it has expired" do
      whole = buy(expiry_weeks: 4)
      Earn.expired(now: t("2026-12-30 09:00"))
      earning = earnings(whole).sole
      assert_equal [ "package_credit_expired", 91_512 ], [ earning.source, earning.amount_cents ]
      assert whole.reload.settled?
    end

    test "credit that comes back after its last day is paid as expired too" do
      part = buy(hours: 2, price_cents: 20_000, expiry_weeks: 4)
      lesson = book("2027-01-05 10:00", at: "2026-12-28 10:00")
      Earn.expired(now: t("2026-12-30 09:00"))
      assert_equal [ 9_565 ], earnings(part).pluck(:amount_cents)

      travel_to t("2026-12-31 09:00")
      lesson.update!(status: "declined")
      Earn.expired(now: Time.current)
      assert_equal [ 9_565, 9_565 ], earnings(part).pluck(:amount_cents)
      assert_equal [ 19_130, 120, 120 ], part.reload.attributes.values_at("paid_out_cents", "earned_minutes", "expired_minutes")
      assert part.settled?
    end

    test "a purchase nothing was paid for (payments off) never pays the coach" do
      purchase = buy(charged_cents: 0)
      assert_equal [ 0, t("2026-12-01 10:00") ], [ purchase.coach_cents, purchase.settled_at ]
      play("2026-12-14 10:00")
      Earn.expired(now: t("2028-01-01 09:00"))
      assert_empty earnings(purchase)
    end

    test "credit that wasn't bought in a purchase pays nothing when it is used" do
      travel_to t("2026-12-01 10:00")
      give_credit(sarah, 60)
      lesson = play("2026-12-14 10:00")
      assert_equal "used", lesson.credit_uses.sole.status
      assert_empty CoachEarning.where(lesson: lesson)
    end
  end
end
