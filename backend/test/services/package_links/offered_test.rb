require "test_helper"

# PackageLinks::Offered makes a link for two people, so it asks the one rule for switched-off accounts itself
# (Identity::Access), whoever calls it.
class PackageLinks::OfferedTest < ActiveSupport::TestCase
  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
  end

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def offered = PackageLinks::Offered.new(coach, lisa, now: Time.current)

  test "a student picks a package and gets a link of their own" do
    link = offered.link_for(@package.id)
    assert_equal [ lisa, @package, true ], [ link.payer, link.package, link.from_booking_page ]
  end

  test "a package the coach paused, or priced below HiCoach's fee on it, isn't shown and can't be picked" do
    paused = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 5, price_cents: 50_000, status: "paused")
    below = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 2, price_cents: 18_000)
    below.update_columns(price_cents: Package.min_price_cents(2) - 1)
    assert_equal [ @package.id ], offered.offers.map(&:id)
    [ paused, below ].each do |package|
      assert_equal "package_not_offered", assert_raises(Requests::Refused) { offered.link_for(package.id) }.code
    end
    assert_equal 0, PackageLink.count
  end

  test "no link is made for a student whose account is switched off" do
    lisa.update!(switched_off_at: Time.current)
    refused = assert_raises(Requests::Refused) { offered.link_for(@package.id) }
    assert_equal "person_switched_off", refused.code
    assert_equal 0, PackageLink.count
  end
end
