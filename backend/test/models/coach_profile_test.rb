require "test_helper"

class CoachProfileTest < ActiveSupport::TestCase
  test "slug comes from the coach's name and gets a number when taken" do
    a = coach_profiles(:daniel)
    b = CoachProfile.create!(user: users(:daniel_two)) # also named Daniel Reyes
    assert_equal "daniel-reyes", a.slug
    assert_equal "daniel-reyes-2", b.slug
  end

  test "a new coach's address is one the coach could have picked: not a site word, 3 or more characters, always something" do
    slugs = [ "Home", "Al", "Support", "李小龙", "A" * 40, "Daniel Reyes", "Jo_Tan" ].map do |name|
      CoachProfile.create!(user: User.create!(email: "x#{name.hash.abs}@example.sg", name: name, roles: [], password: "correct-horse")).slug
    end
    assert_equal [ "home-2", "al-2", "support-2", "coach-2", "a" * 30, "daniel-reyes-2", "jo-tan" ], slugs
    assert(slugs.all? { Coach::BookingPage.usable?(_1) })
  end

  test "settings start at the spec's defaults" do
    c = coach_profiles(:new_coach)
    assert_equal [ 24, nil, 0, 0, 15, nil, [], [], false ],
                 [ c.cancellation_window_hours, c.cancellation_night_before_minute, c.minimum_notice_hours, c.travel_minutes,
                   c.weather_step_minutes, c.reschedule_times_limit, c.surcharge_tiers, c.tags, c.surcharge_when_no_trip ]
    assert_equal({ cancellation_window_hours: 24, cancellation_night_before_minute: nil, weather_step_minutes: 15,
                   surcharge_tiers: [], surcharge_when_no_trip: false }, c.booked_settings)
  end

  test "each setting takes only its choices" do
    c = coach_profiles(:new_coach)
    { cancellation_window_hours: 3, cancellation_night_before_minute: 17 * 60, minimum_notice_hours: 4, travel_minutes: 7,
      weather_step_minutes: 10, reschedule_times_limit: 4, tags: [ "free_coffee" ], trips_start_from: "x" * 121 }.each do |field, value|
      assert_not c.dup.tap { _1.assign_attributes(field => value, slug: "other-#{field.to_s.tr('_', '-')}") }.valid?, field
    end
    assert c.tap { _1.assign_attributes(cancellation_window_hours: 2, cancellation_night_before_minute: 22 * 60, minimum_notice_hours: 24,
                                        travel_minutes: 30, weather_step_minutes: 60, reschedule_times_limit: 0,
                                        tags: %w[kid_friendly court_provided]) }.valid?
  end

  test "surcharge tiers: up to 5, whole km and whole dollars, nearest first" do
    c = coach_profiles(:new_coach)
    c.surcharge_tiers = [ { "km" => 5, "cents" => 3000 }, { "km" => 10, "cents" => 4000 } ]
    assert c.valid?
    [ [ { "km" => 10, "cents" => 4000 }, { "km" => 5, "cents" => 3000 } ],
      [ { "km" => 5, "cents" => 3050 } ],
      [ { "km" => 0, "cents" => 3000 } ],
      [ { "km" => 5, "cents" => 3000 }, { "km" => 5, "cents" => 4000 } ],
      (1..6).map { { "km" => _1, "cents" => 1000 } } ].each do |tiers|
      c.surcharge_tiers = tiers
      assert_not c.valid?, tiers.inspect
    end
  end

  test "the coach can always offer one new time, even with reschedules off" do
    c = coach_profiles(:new_coach)
    assert_nil c.reschedule_times_for_coach
    c.reschedule_times_limit = 0
    assert_equal 1, c.reschedule_times_for_coach
    c.reschedule_times_limit = 3
    assert_equal 3, c.reschedule_times_for_coach
  end

  test "slug is lowercase letters, digits and hyphens" do
    assert_not CoachProfile.new(user: users(:daniel), slug: "Daniel Reyes!").valid?
  end

  test "each place the coach's trips start from is kept, with the time it was set" do
    coach = coach_profiles(:daniel)
    home, office = %w[home office].map { Place.create!(google_place_id: "ChIJ#{_1}0000", address: _1) }
    travel_to(t("2026-12-01 09:00")) { coach.update!(trips_start_place: home) }
    travel_to(t("2026-12-10 09:00")) { coach.update!(trips_start_place: office) }
    travel_to(t("2026-12-11 09:00")) { coach.update!(travel_minutes: 30, trips_start_place: office) }
    travel_to(t("2026-12-12 09:00")) { coach.update!(trips_start_place: nil) }
    assert_equal [ [ home.id, t("2026-12-01 09:00") ], [ office.id, t("2026-12-10 09:00") ], [ nil, t("2026-12-12 09:00") ] ],
                 coach.trip_starts.order(:started_at).pluck(:place_id, :started_at)
  end
end
