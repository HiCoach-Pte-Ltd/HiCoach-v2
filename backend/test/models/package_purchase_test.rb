require "test_helper"

class PackagePurchaseTest < ActiveSupport::TestCase
  def daniel = coach_profiles(:daniel)

  def package = @package ||= Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)

  def purchase(**attributes)
    PackagePurchase.new({ package: package, coach_profile: daniel, sport: sports(:tennis), payer: users(:sarah_koh), hours: 10,
                          price_cents: 95_500, expiry_weeks: 52, payout: "per_lesson" }.merge(attributes))
  end

  test "a purchase starts unpaid, and knows what the coach receives for it and for each hour" do
    made = purchase.tap(&:save!)
    assert_equal [ "starting", 0, 0 ], [ made.status, made.charged_cents, made.paid_out_cents ]
    assert_not made.paid?
    assert_equal [ 600, 0, 0 ], [ made.minutes, made.coach_cents, made.hour_cents ]

    made.update!(status: "paid", charged_cents: 95_500)
    assert made.paid?
    assert_equal [ 91_512, 9_151 ], [ made.coach_cents, made.hour_cents ]
    assert_not made.settled?
    assert_not made.upfront?
  end

  test "the status and the payout are from their lists" do
    assert_not purchase(status: "refunded").valid?
    assert_not purchase(payout: "monthly").valid?
    assert_not purchase(hours: 0).valid?
    assert purchase(payout: "upfront").valid?
  end

  test "a link is bought once, and its address carries only a code" do
    link = PackageLink.create!(coach_profile: daniel, package: package)
    assert_match(/\A[0-9A-HJKMNP-TV-Z]{10}\z/, link.code)
    assert link.url.end_with?("/p/#{link.display_code}")
    assert_equal link, PackageLink.find_by_code(link.display_code.downcase)
    assert_not link.bought?

    purchase(package_link: link, status: "paid").save!
    assert link.reload.bought?
    assert_raises(ActiveRecord::RecordNotUnique) { purchase(package_link: link, status: "paid").save! }
    assert purchase(package_link: link, status: "failed").save
  end
end
