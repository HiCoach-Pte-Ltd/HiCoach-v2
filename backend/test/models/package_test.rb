require "test_helper"

class PackageTest < ActiveSupport::TestCase
  def package(**attributes)
    Package.new({ coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 75_000 }.merge(attributes))
  end

  test "a package is 2 to 100 whole hours, on offer for 52 weeks and Paid per lesson unless said" do
    made = package.tap(&:save!)
    assert_equal [ 52, "per_lesson", "active" ], [ made.expiry_weeks, made.payout, made.status ]
    assert made.active?
    assert_not made.upfront?

    assert_not package(hours: 1).valid?
    assert_not package(hours: 101, price_cents: 500_000).valid?
    assert package(hours: 2, price_cents: 104).valid?
    assert package(hours: 100, price_cents: 10_000_000).valid?
  end

  test "the price is at least the minimum charge and at most S$1,000 for each hour" do
    assert_not package(price_cents: 103).valid?
    assert_not package(price_cents: 1_000_001).valid?
    assert package(price_cents: 1_000_000).valid?
    assert_equal 500_000, Package.max_price_cents(5)
  end

  test "the weeks, the payout and the status are from their lists; kept leaves out the deleted" do
    assert_not package(expiry_weeks: 3).valid?
    assert_not package(expiry_weeks: 105).valid?
    assert_not package(payout: "monthly").valid?
    assert_not package(status: "gone").valid?

    kept = package(status: "paused").tap(&:save!)
    package(status: "deleted").save!
    assert_equal [ kept ], Package.kept.to_a
    assert kept.paused?
  end
end
