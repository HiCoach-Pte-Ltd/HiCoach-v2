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

  test "no link is made for a student whose account is switched off" do
    lisa.update!(switched_off_at: Time.current)
    refused = assert_raises(Requests::Refused) { offered.link_for(@package.id) }
    assert_equal "person_switched_off", refused.code
    assert_equal 0, PackageLink.count
  end
end
