require "test_helper"

class CoachSportTest < ActiveSupport::TestCase
  test "stores the hourly rate as integer cents" do
    profile = coach_profiles(:daniel)
    sport = sports(:tennis)
    cs = CoachSport.create!(coach_profile: profile, sport: sport, hourly_rate_cents: 8000)
    assert_equal 8000, cs.reload.hourly_rate_cents
  end

  test "rate must be a positive whole number" do
    assert_not CoachSport.new(hourly_rate_cents: 0).valid?
    assert_not CoachSport.new(hourly_rate_cents: 80.5).valid?
  end

  test "a coach teaches a sport once" do
    profile = coach_profiles(:daniel)
    sport = sports(:tennis)
    CoachSport.create!(coach_profile: profile, sport: sport, hourly_rate_cents: 8000)
    assert_not CoachSport.new(coach_profile: profile, sport: sport, hourly_rate_cents: 9000).valid?
  end
end
