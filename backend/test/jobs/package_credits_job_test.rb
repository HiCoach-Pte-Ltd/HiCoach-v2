require "test_helper"

# Every hour: expired package credit pays the coach, and unfinished package payments are asked
# about again (Packages::Earn and Packages::Buy, which have the detailed tests).
class PackageCreditsJobTest < ActiveJob::TestCase
  test "expired credit pays the coach from the day after its last day" do
    daniel, sarah = coach_profiles(:daniel), users(:sarah_koh)
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, expiry_weeks: 4)
    purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: sarah, hours: 10,
                                       price_cents: 95_500, expiry_weeks: 4, payout: "per_lesson")
    Packages::Buy.grant(purchase, charged_cents: 95_500, now: t("2026-12-01 10:00"))

    travel_to(t("2026-12-29 12:00")) { PackageCreditsJob.perform_now }
    assert_empty CoachEarning.where(package_purchase: purchase)

    travel_to(t("2026-12-30 00:05")) { PackageCreditsJob.perform_now }
    earning = CoachEarning.where(package_purchase: purchase).sole
    assert_equal [ "package_credit_expired", 91_512, t("2026-12-30 00:05") ], [ earning.source, earning.amount_cents, earning.earned_at ]
  end

  test "expired credit that can't be paid is reported, and the next package's still is" do
    daniel = coach_profiles(:daniel)
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, expiry_weeks: 4)
    purchases = %i[sarah_koh lisa].map do |payer|
      purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: users(payer), hours: 10,
                                         price_cents: 95_500, expiry_weeks: 4, payout: "per_lesson")
      Packages::Buy.grant(purchase, charged_cents: 95_500, now: t("2026-12-01 10:00"))
      purchase
    end
    bad, good = purchases.sort_by { _1.reload.credit_batch.id }
    pay = Packages::Earn.method(:pay)
    failing = ->(purchase, *rest, **with) { purchase == bad ? raise(KeyError) : pay.call(purchase, *rest, **with) }

    travel_to(t("2026-12-30 00:05")) do
      reports = Packages::Earn.stub(:pay, failing) { capture_error_reports(KeyError) { PackageCreditsJob.perform_now } }
      assert_equal [ "PackagePurchase #{bad.id}" ], reports.map { _1.context[:expired_credit_not_paid] }
      assert_equal [ good ], CoachEarning.where(source: "package_credit_expired").map(&:package_purchase)

      PackageCreditsJob.perform_now
      assert_equal [ 91_512, 91_512 ], CoachEarning.where(source: "package_credit_expired").pluck(:amount_cents)
    end
  end

  test "a step that fails is reported to staff, and the ones after it still run" do
    swept = []
    reports = Packages::Earn.stub(:expired, ->(**) { raise KeyError }) do
      Packages::Renew.stub(:sweep, ->(**) { swept << "renewals" }) do
        Coach::RemovedPayout.stub(:sweep, ->(**) { swept << "removed coaches" }) do
          capture_error_reports(KeyError) { PackageCreditsJob.perform_now }
        end
      end
    end
    assert_equal [ [ "expired_credit" ], [ "renewals", "removed coaches" ] ],
                 [ reports.map { _1.context[:package_credits_step] }, swept ]
  end

  test "runs every hour in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      task = config.fetch(env).fetch("package_credits")
      assert_equal "PackageCreditsJob", task["class"]
      runs = Fugit.parse(task["schedule"]).then { |cron| [ cron.next_time(t("2026-12-15 16:57:30")), cron.next_time(t("2026-12-15 17:09")) ] }
      assert_equal [ t("2026-12-15 17:09"), t("2026-12-15 18:09") ], runs.map { _1.to_t.in_time_zone }
    end
  end
end
