require "test_helper"
require Rails.root.join("test/support/explore_world")

class Explore::SportsTest < ActiveSupport::TestCase
  include ExploreWorld

  def self.now = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 10:00")
  NOW = now

  setup { travel_to(NOW) }

  test "lists the sports of listed coaches, the one with most coaches first" do
    make_coach("A One", rates: { "Tennis" => 8000 })
    make_coach("B Two", rates: { "Tennis" => 8000, "Pickleball" => 6000 })
    make_coach("C Three", rates: { "Padel" => 5000 })

    list = Explore::Sports.call(now: NOW)
    assert_equal [ [ "tennis", "Tennis", 2 ], [ "padel", "Padel", 1 ], [ "pickleball", "Pickleball", 1 ] ], list.map { [ _1.key, _1.name, _1.coaches ] }
  end

  test "leaves out a sport whose only coach isn't listed" do
    make_coach("Tennis Coach")
    switched_off = make_coach("Off Coach", rates: { "Squash" => 7000 })
    switched_off.user.update_columns(switched_off_at: NOW)
    hours_missing = make_coach("No Hours", rates: { "Padel" => 5000 }, hours: false)
    pointy = make_coach("Pointy", rates: { "Golf" => 9000 })
    give_points(pointy, 5, now: NOW)
    Sport.find_or_create_by!(name: "Nobody's sport")

    assert_equal [ "tennis" ], Explore::Sports.call(now: NOW).map(&:key)
    assert hours_missing
  end

  test "a sport the coach has no rate for yet isn't counted" do
    coach = make_coach("Rate Waits")
    CoachSport.create!(coach_profile: coach, sport: Sport.create!(name: "Squash"))
    assert_equal [ "tennis" ], Explore::Sports.call(now: NOW).map(&:key)
  end
end
