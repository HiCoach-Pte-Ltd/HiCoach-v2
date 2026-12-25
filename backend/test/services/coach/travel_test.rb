require "test_helper"

module Coach
  # Travel to lessons and what an hour earns with it (spec, "Earnings dashboard"). Sat 12 Dec 2026, 8:45
  # am. Ben has no lessons in the sample data. An S$80 lesson pays the coach S$76.12, and the test's
  # Google drives 600 metres a minute.
  class TravelTest < ActiveSupport::TestCase
    setup do
      @home, @kallang, @east = %w[home kallang east].map { Place.create!(google_place_id: "ChIJ#{_1}0000", address: _1.capitalize) }
      coach.update!(trips_start_place: @home)
    end

    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:new_coach)

    # {period:, distances: {[from, to] => metres}} -> the answer; @asked keeps what Google was asked.
    def travel(period = nil, distances: {})
      with_trips do |google|
        distances.each { |(from, to), metres| google.distances[[ from.google_place_id, to.google_place_id ]] = metres }
        Travel.new(coach, period: period, now: now).call.tap { @asked = google.asked }
      end
    end

    def why_not = Travel.new(coach, now: now).why_not

    def lesson(starts, place, learner: :marcus, minutes: 60, status: "completed", **attributes)
      create_confirmed(learner: learner, starts_at: t(starts), ends_at: t(starts) + minutes.minutes, coach_profile: coach, status: status, place: place,
                       location_name: place&.address || "The usual court", **attributes)
    end

    test "two students of one name say when their last lesson was, by how far and by the hour" do
      learners(:priya).update!(name: "Alex Tan")
      lesson("2026-12-07 15:00", @kallang, learner: :alex)
      lesson("2026-12-08 15:00", @kallang, learner: :priya)
      page = travel(distances: { [ @home, @kallang ] => 9_000 })
      assert_equal [ "1 lesson · last lesson Mon 7 Dec", "1 lesson · last lesson Tue 8 Dec" ], page[:distance][:rows].map { _1[:note] }.sort
      hours = page[:hourly][:students]
      assert_equal [ "1 h taught, 15 min travel · last lesson Mon 7 Dec", "1 h taught, 15 min travel · last lesson Tue 8 Dec" ], hours.map { _1[:note] }.sort
      assert_not hours.first.key?(:learner_id)
    end

    test "each trip is from the lesson before, or from the start when that ended over an hour earlier" do
      lesson("2026-12-07 09:00", @kallang, learner: :priya)
      lesson("2026-12-07 10:30", @east)
      lesson("2026-12-07 15:00", @kallang, learner: :alex)
      page = travel(distances: { [ @home, @kallang ] => 9_000, [ @kallang, @east ] => 6_000 })

      assert_equal [ "24 km", "to 3 lessons this month" ], page[:distance].values_at(:line, :to)
      assert_equal [ [ "Alex Tan", "9 km", "1 lesson" ], [ "Priya Lim", "9 km", "1 lesson" ], [ "Marcus Tan", "6 km", "1 lesson" ] ],
                   page[:distance][:rows].map { _1.values_at(:name, :line, :note) }
      assert_equal [ "S$62", "S$76" ], page[:hourly].values_at(:with_travel, :teaching), "3 hours taught and 40 minutes of travel"
      assert_equal [ [ "Marcus Tan", "S$65 an hour", "1 h taught, 10 min travel" ], [ "Alex Tan", "S$61 an hour", "1 h taught, 15 min travel" ],
                     [ "Priya Lim", "S$61 an hour", "1 h taught, 15 min travel" ] ], page[:hourly][:students].map { _1.values_at(:name, :line, :note) }
      assert_equal [ [ "East", "1 h taught, 10 min travel" ], [ "Kallang", "2 h taught, 30 min travel" ] ],
                   page[:hourly][:places].map { _1.values_at(:name, :note) }
      assert_nil page[:note]
      assert_equal 2, @asked.size, "each pair of places is asked for once"
    end

    test "several lessons of a student are added up, also under a kilometre" do
      lesson("2026-12-07 09:00", @kallang)
      lesson("2026-12-08 09:00", @kallang)
      row = ->(metres) { travel(distances: { [ @home, @kallang ] => metres })[:distance][:rows].sole.values_at(:line, :note) }
      assert_equal [ "18 km", "2 lessons, about 9 km each" ], row[9_000]
      assert_equal [ "0.8 km", "2 lessons, about 0.4 km each" ], row[400]
    end

    test "an hour's gap still counts as the lesson before; another day doesn't" do
      lesson("2026-12-07 09:00", @kallang)
      lesson("2026-12-07 11:00", @east)
      lesson("2026-12-08 22:30", @kallang)
      lesson("2026-12-09 00:15", @east)
      travel
      assert_equal [ [ @home, @kallang ], [ @kallang, @east ], [ @home, @east ] ].map { |pair| pair.map(&:google_place_id) }.sort, @asked.sort
    end

    test "a gap of more than an hour is travelled to from home" do
      lesson("2026-12-07 09:00", @kallang)
      lesson("2026-12-07 11:01", @east)
      travel
      assert_equal [ [ @home, @kallang ], [ @home, @east ] ].map { |pair| pair.map(&:google_place_id) }.sort, @asked.sort
    end

    test "a group class counts in the totals and under its place, and in no student's row" do
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-07 09:00"), ends_at: t("2026-12-07 10:30"),
                                       location_name: "Kallang", place: @kallang, capacity: 4, rates: (1..4).to_h { [ _1.to_s, 5000 ] })
      GroupClassPlace.create!(group_class: group_class, learner: learners(:chloe), payer: users(:lisa))
      GroupClassPlace.create!(group_class: group_class, learner: learners(:priya), payer: users(:priya))
      lesson("2026-12-07 11:00", @east)
      page = travel(distances: { [ @home, @kallang ] => 18_000, [ @kallang, @east ] => 6_000 })
      assert_equal [ "24 km", "to 1 lesson and 1 group class this month" ], page[:distance].values_at(:line, :to)
      assert_equal [ [ "Marcus Tan", "6 km" ] ], page[:distance][:rows].map { _1.values_at(:name, :line) }
      # Two places at S$75 for 1.5 hours pay S$71.30 each, so S$142.60, with 30 minutes of travel.
      assert_equal [ [ "Kallang", 7130, "1 h 30 min taught, 30 min travel" ], [ "East", 6524, "1 h taught, 10 min travel" ] ],
                   page[:hourly][:places].map { _1.values_at(:name, :cents, :note) }
      assert_equal [ "Marcus Tan" ], page[:hourly][:students].pluck(:name)
      assert_equal "S$87", page[:hourly][:teaching]

      group_class.update_columns(weather_stopped_at: t("2026-12-07 09:45"), weather_played_minutes: 45)
      page = travel(distances: { [ @home, @kallang ] => 18_000, [ @kallang, @east ] => 6_000 })
      assert_equal "45 min taught, 30 min travel", page[:hourly][:places].find { _1[:name] == "Kallang" }[:note]

      group_class.update_columns(place_id: nil)
      assert_equal "1 lesson and 1 group class left out: the place was typed, not picked from the list.", travel[:note],
                   "the lesson straight after it has no known start either"
    end

    test "the time weather stopped isn't taught, and isn't earned twice" do
      WeatherReport.create!(lesson: lesson("2026-12-07 09:00", @kallang), reported_by: coach.user, stopped_at: t("2026-12-07 09:30"), step_minutes: 15,
                            played_minutes: 30, unplayed_minutes: 30, reported_at: t("2026-12-07 09:35"))
      hourly = travel(distances: { [ @home, @kallang ] => 6_000 })[:hourly]
      assert_equal [ "S$76", "S$57" ], hourly.values_at(:teaching, :with_travel), "S$38.06 for 30 minutes and 10 of travel"
    end

    test "lessons that can't be measured are left out, and the note says why" do
      assert_equal "This fills in after your first lesson in this time.", why_not
      lesson("2026-12-07 09:00", nil)
      assert_equal "No trip can be measured: the places were typed, not picked from the list.", why_not
      assert_equal [ nil, nil ], travel.values_at(:hourly, :distance)
      assert_empty @asked
      lesson("2026-12-08 09:00", @kallang)
      lesson("2026-12-09 09:00", @east)
      page = travel(distances: { [ @home, @east ] => nil })
      assert_equal [ "to 1 lesson this month", "1 lesson left out: the place was typed, not picked from the list. 1 lesson left out: Google Maps has no route there." ],
                   [ page[:distance][:to], page[:note] ]
      assert_nil why_not
      coach.trip_starts.delete_all
      assert_equal "To see this, pick where your trips start in Settings.", why_not
    end

    test "a lesson is measured from where trips started back then" do
      coach.trip_starts.delete_all
      [ [ @home, "2026-10-01 09:00" ], [ nil, "2026-12-05 09:00" ], [ @east, "2026-12-06 09:00" ] ].each { |place, at| coach.trip_starts.create!(place: place, started_at: t(at)) }
      lesson("2026-12-01 09:00", @kallang)
      lesson("2026-12-05 12:00", @kallang)
      lesson("2026-12-07 09:00", @kallang)
      page = travel(distances: { [ @home, @kallang ] => 9_000, [ @east, @kallang ] => 2_000 })
      assert_equal "20 km", page[:distance][:line], "twice 9 km from home, which still held when the place was cleared, then 2 km"

      coach.trip_starts.where(place: @home).delete_all
      assert_equal "6 km", travel(distances: { [ @east, @kallang ] => 2_000 })[:distance][:line], "before the first place set, that first one"
    end

    test "only lessons that went ahead in the period" do
      lesson("2026-11-10 09:00", @kallang)
      lesson("2026-12-07 09:00", @kallang, status: "cancelled")
      lesson("2026-12-20 09:00", @kallang, status: "confirmed")
      assert_nil travel[:distance]
      assert_equal "to 1 lesson in November 2026", travel("2026-11")[:distance][:to]
    end

    test "a long period measures the trips made most often, up to a limit" do
      places = (1..Travel::MOST_PAIRS + 1).map { Place.create!(google_place_id: "ChIJplace#{_1}0000", address: "Place #{_1}") }
      places.each_with_index { |place, i| lesson("2026-12-0#{i % 9 + 1} #{format('%02d', 6 + i / 9 * 3)}:00", place) }
      lesson("2026-12-10 06:00", places.last)
      page = travel
      assert_equal Travel::MOST_PAIRS, @asked.size
      assert_equal "to #{Travel::MOST_PAIRS + 1} lessons this month", page[:distance][:to], "the place with two lessons is among them"
      assert_equal "1 lesson left out: only your 40 most common trips are measured.", page[:note]
    end

    test "when Google doesn't answer there are no figures" do
      lesson("2026-12-07 09:00", @kallang)
      with_trips do |google|
        google.down = true
        assert_raises(Trips::Unavailable) { Travel.new(coach, now: now).call }
      end
      assert_raises(Trips::Unavailable) { Travel.new(coach, now: now).call }
    end
  end
end
