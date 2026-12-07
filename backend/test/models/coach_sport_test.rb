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

  test "the hourly rate can't be under the S$1.04 minimum charge" do
    assert CoachSport.new(hourly_rate_cents: 103).tap(&:valid?).errors.of_kind?(:hourly_rate_cents, :greater_than_or_equal_to)
    assert_not CoachSport.new(hourly_rate_cents: 104).tap(&:valid?).errors.include?(:hourly_rate_cents)
  end

  test "the rate can wait for the set-up path's Rate step, and S$1,000 is the most" do
    assert CoachSport.new(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: nil).valid?
    assert CoachSport.new(hourly_rate_cents: 100_001).tap(&:valid?).errors.include?(:hourly_rate_cents)
  end

  test "a coach teaches a sport once" do
    profile = coach_profiles(:daniel)
    sport = sports(:tennis)
    CoachSport.create!(coach_profile: profile, sport: sport, hourly_rate_cents: 8000)
    assert_not CoachSport.new(coach_profile: profile, sport: sport, hourly_rate_cents: 9000).valid?
  end
end
