require "test_helper"

# Searching for a place and saving the one picked (spec, "Lesson places from Google Maps, 8 Dec 2026").
class PlacesTest < ActiveSupport::TestCase
  KALLANG = "ChIJkallang01".freeze

  test "place search is off without a key, and on with one" do
    assert_not Places.on?
    with_places { assert Places.on? }
    assert_not Places.on?
  end

  test "suggestions come from Google once three letters are typed" do
    with_places do |google|
      assert_equal [], Places.suggest("ka")
      assert_equal [], Places.suggest("  k a ".delete(" "))
      assert_empty google.searches

      names = Places.suggest("  Kallang   tennis ", session: "abc-123").map(&:name)
      assert_equal [ "Kallang Tennis Centre" ], names
      assert_equal [ [ "Kallang tennis", "abc-123" ] ], google.searches
    end
  end

  test "what is typed is cut to 120 characters, and a session that isn't one is dropped" do
    with_places do |google|
      Places.suggest("k" * 300, session: "not a session!")
      assert_equal [ [ "k" * 120, nil ] ], google.searches
    end
  end

  test "picking a place saves it with its address and position" do
    with_places do |google|
      place = travel_to(t("2026-12-12 09:00")) { Places.pick(KALLANG, session: "abc-123") }
      assert place.persisted?
      assert_equal KALLANG, place.google_place_id
      assert_equal "Kallang Tennis Centre, 52 Stadium Rd, Singapore", place.address
      assert_equal [ BigDecimal("1.306412"), BigDecimal("103.874508") ], [ place.latitude, place.longitude ]
      assert_equal t("2026-12-12 09:00"), place.position_fetched_at
      assert_equal [ [ KALLANG, "abc-123" ] ], google.lookups
    end
  end

  test "picking a place already saved asks Google nothing while its position is fresh" do
    with_places do |google|
      first = Places.pick(KALLANG, now: t("2026-12-01 09:00"))
      again = Places.pick(KALLANG, now: t("2026-12-30 09:00"))
      assert_equal first, again
      assert_equal 1, google.lookups.size
      assert_equal 1, Place.count
    end
  end

  test "after 30 days the position is asked for again, on the same row" do
    with_places do |google|
      first = Places.pick(KALLANG, now: t("2026-12-01 09:00"))
      again = Places.pick(KALLANG, now: t("2026-12-31 09:00"))
      assert_equal first, again
      assert_equal 2, google.lookups.size
      assert_equal t("2026-12-31 09:00"), again.position_fetched_at
    end
  end

  test "refresh leaves a fresh position alone and fetches one that was cleared" do
    with_places do |google|
      place = Places.pick(KALLANG, now: t("2026-12-01 09:00"))
      assert_equal place, Places.refresh(place, now: t("2026-12-02 09:00"))
      assert_equal 1, google.lookups.size

      Place.clear_old_positions!(now: t("2027-01-05 09:00"))
      place.reload
      assert_nil place.latitude
      refreshed = Places.refresh(place, now: t("2027-01-05 10:00"))
      assert refreshed.position?(t("2027-01-05 10:00"))
      assert_equal [ KALLANG, nil ], google.lookups.last
    end
  end

  test "an id Google doesn't know, or that couldn't be an id, is not found and saves nothing" do
    with_places do |google|
      assert_raises(Places::NotFound) { Places.pick("ChIJnobody") }
      assert_raises(Places::NotFound) { Places.pick("not an id!") }
      assert_raises(Places::NotFound) { Places.pick(nil) }
      assert_equal [ [ "ChIJnobody", nil ] ], google.lookups
      assert_equal 0, Place.count
    end
  end

  test "place search works with a key while Google answers" do
    assert_not Places.working?, "no key"
    with_places do |google|
      assert Places.working?
      google.down = true
      assert_not Places.working?
    end
  end

  test "when Google can't be reached nothing is saved" do
    with_places do |google|
      google.down = true
      assert_raises(Places::Unavailable) { Places.suggest("kallang") }
      assert_raises(Places::Unavailable) { Places.pick(KALLANG) }
      assert_equal 0, Place.count
    end
  end
end
