require "test_helper"
require Rails.root.join("test/support/explore_world")

class TripStartPositionsJobTest < ActiveJob::TestCase
  include ExploreWorld

  def self.now = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 03:59")
  NOW = now

  setup { travel_to(NOW) }

  test "a listed coach's cleared position is read again, through Google's stand-in, and counts for a distance" do
    coach = make_coach("Cleared", place: :kallang, fetched_at: NOW - 31.days)
    Place.clear_old_positions!(now: NOW)
    assert_nil coach.trips_start_place.reload.latitude
    assert_empty Explore::Search.call(area: "geylang", now: NOW).cards.map(&:distance_km).compact

    with_places do |google|
      TripStartPositionsJob.perform_now
      assert_equal [ [ "ChIJkallang01", nil ] ], google.lookups
    end

    place = coach.trips_start_place.reload
    assert place.position?(NOW)
    assert_equal NOW, place.position_fetched_at
    assert_equal [ 2 ], Explore::Search.call(area: "geylang", now: NOW).cards.map(&:distance_km)
  end

  # Slice 11, piece 9: "Group classes" measures from the class's own place.
  test "the cleared place of a listed coach's class anyone can find is read again; a class only for the link is not" do
    coach = make_coach("Ada Low")
    put_class_at(make_class(coach, "Open clinic"), :kallang)
    put_class_at(make_class(coach, "Link only", listed: false), :farrer)
    Place.update_all(position_fetched_at: NOW - 31.days)
    Place.clear_old_positions!(now: NOW)

    with_places do |google|
      TripStartPositionsJob.perform_now
      assert_equal [ [ "ChIJkallang01", nil ] ], google.lookups
    end
    assert Place.find_by!(google_place_id: "ChIJkallang01").position?(NOW)
  end

  test "a position that is still valid is not read again" do
    make_coach("Fresh", place: :kallang, fetched_at: NOW - 29.days)
    with_places do |google|
      TripStartPositionsJob.perform_now
      assert_empty google.lookups
    end
  end

  test "a coach who isn't listed is not read" do
    pointy = make_coach("Pointy", place: :kallang, fetched_at: NOW - 31.days)
    give_points(pointy, 5, now: NOW)
    off = make_coach("Off", place: :farrer, fetched_at: NOW - 31.days)
    off.user.update_columns(switched_off_at: NOW)
    make_coach("No Hours", hours: false)
    with_places do |google|
      TripStartPositionsJob.perform_now
      assert_empty google.lookups
    end
  end

  test "a place two coaches share is read once, and a coach with no trip start asks nothing" do
    make_coach("One", place: :kallang, fetched_at: NOW - 31.days)
    make_coach("Two", place: :kallang, fetched_at: NOW - 31.days)
    make_coach("None")
    with_places do |google|
      TripStartPositionsJob.perform_now
      assert_equal 1, google.lookups.size
    end
  end

  test "with Google down it stops without failing, and with place search off it does nothing" do
    make_coach("One", place: :kallang, fetched_at: NOW - 31.days)
    make_coach("Two", place: :farrer, fetched_at: NOW - 31.days)
    with_places do |google|
      google.down = true
      assert_nothing_raised { TripStartPositionsJob.perform_now }
      assert_empty google.lookups
    end
    assert_nothing_raised { TripStartPositionsJob.perform_now }
  end

  test "a place Google no longer knows is skipped and the next is still read" do
    # The unknown place has waited a day longer, so it is read first.
    unknown = make_coach("Unknown", place: :kallang, fetched_at: NOW - 32.days)
    unknown.trips_start_place.update_columns(google_place_id: "ChIJgone", position_fetched_at: NOW - 32.days)
    make_coach("Known", place: :farrer, fetched_at: NOW - 31.days)
    with_places do |google|
      assert_nothing_raised { TripStartPositionsJob.perform_now }
      assert_equal [ "ChIJgone", "ChIJfarrer02" ], google.lookups.map(&:first)
    end
    assert Place.find_by!(google_place_id: "ChIJfarrer02").position?(NOW)
  end

  test "runs every day in development and production, after the positions are cleared" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      entry = config.fetch(env).fetch("trip_start_positions")
      assert_equal "TripStartPositionsJob", entry["class"]
      assert_equal "59 3 * * * Asia/Singapore", entry["schedule"]
    end
  end
end
