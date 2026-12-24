require "test_helper"

# Group classes in the coach's Schedule and Home (spec, "Classes in Schedule and Home", 8 Dec 2026).
class Coach::GroupClassesOnScheduleAndHomeTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def schedule = Coach::Schedule.new(coach, now: now).call
  def home = Coach::HomeSummary.new(coach, now: now).call

  # What Daniel has booked for the rest of December without any class: five S$80 lessons on a card,
  # after the fee. Five more are paid with credit that puts nothing more in the wallet.
  BOOKED_LESSONS = 5 * 7_612

  # A 90-minute class for up to 4, needing 2, with the learners named in it.
  def make_class(starts_at, joined: [], **attributes)
    group_class = GroupClass.create!({ coach_profile: coach, sport: sports(:tennis), starts_at: t(starts_at),
                                       ends_at: t(starts_at) + 90.minutes, location_name: "Kallang Tennis Centre",
                                       capacity: 4, min_students: 2, title: "Beginners' clinic",
                                       rates: { "2" => 6000, "3" => 5000, "4" => 5500 },
                                       created_at: t("2026-12-01 09:00") }.merge(attributes))
    joined.each { GroupClassPlace.create!(group_class: group_class, learner: learners(_1), payer: users(:lisa)) }
    group_class
  end

  test "a class that is over says how it ended, on Schedule and Home" do
    group_class = make_class("2026-12-12 08:00", joined: %i[chloe marcus])
    ended = lambda do |at|
      group_class.reload
      [ GroupClasses::Card.between(coach, t("2026-12-12 00:00"), t("2026-12-13 00:00"), now: at),
        Coach::HomeSummary.new(coach, now: at).call.dig(:today, :group_classes) ].map { |cards| cards.sole[:ended] }.uniq.sole
    end
    assert_nil ended.(t("2026-12-12 09:29"))
    assert_equal "completed", ended.(t("2026-12-12 09:30"))
    report = NoShowReport.create!(group_class_place: group_class.places.last, reported_by: users(:lisa), reported_at: t("2026-12-12 08:15"), status: "waiting")
    assert_nil ended.(t("2026-12-12 09:29"))
    assert_equal "waiting_for_answer", ended.(t("2026-12-12 09:30")), "the coach's answer decides whether anybody pays"
    report.update!(status: "withdrawn")
    assert_equal "completed", ended.(t("2026-12-12 09:30"))
    group_class.update!(weather_stopped_at: t("2026-12-12 08:20"), weather_played_minutes: 30)
    assert_equal "stopped_by_weather", ended.(t("2026-12-12 09:30"))
    assert_equal "stopped_by_weather", ended.(t("2026-12-12 08:40")), "from the moment it was stopped, as a lesson says it"

    place = group_class.places.first
    NoShowReport.create!(group_class_place: place, reported_by: users(:lisa), reported_at: t("2026-12-12 08:15"), status: "accepted", answered_at: t("2026-12-12 08:40"))
    assert_equal "missed_by_coach", ended.(t("2026-12-12 08:40")), "nobody pays for it, whatever the weather did"
  end

  test "Schedule lists a class from when it is made, with how many have joined" do
    group_class = make_class("2026-12-16 08:00", location_detail: "Court 3")
    assert_equal [ { id: group_class.id, title: "Beginners' clinic", starts_at: "2026-12-16T08:00:00+08:00",
                     ends_at: "2026-12-16T09:30:00+08:00", location_name: "Kallang Tennis Centre", place_line: "Kallang Tennis Centre · Court 3", capacity: 4, joined: 0,
                     joined_line: "0 of 4 joined", weekly: false, ended: nil, rain: nil } ], schedule[:group_classes]

    GroupClassPlace.create!(group_class: group_class, learner: learners(:chloe), payer: users(:lisa))
    GroupClassPlace.create!(group_class: group_class, learner: learners(:marcus), payer: users(:lisa))
    assert_equal [ 2, "2 of 4 joined" ], schedule[:group_classes].first.values_at(:joined, :joined_line)
  end

  test "a class within 24 hours at a picked place shows NEA's forecast, on Schedule and on Home" do
    place = Place.create!(google_place_id: "ChIJkallang01", latitude: 1.306412, longitude: 103.874508, position_fetched_at: now - 1.day)
    # Kallang Tennis Centre is nearest the point NEA labels "south".
    WeatherFeed.create!(name: "nea_day", fetched_at: now - 10.minutes, payload: { "periods" => [
      { "from" => t("2026-12-12 12:00").iso8601, "to" => t("2026-12-12 18:00").iso8601, "regions" => { "south" => "Thundery Showers" } },
      { "from" => t("2026-12-13 06:00").iso8601, "to" => t("2026-12-13 12:00").iso8601, "regions" => { "south" => "Fair (Day)" } }
    ] })
    today = make_class("2026-12-12 16:00", joined: %i[chloe], place: place)
    make_class("2026-12-12 18:00")                                  # its place was only typed
    tomorrow = make_class("2026-12-13 07:30", joined: %i[chloe], place: place) # the next thing on a later day

    rain = { forecast: "Thundery showers", line: "NEA's forecast: thundery showers", card_line: "Thundery showers", check: nil }
    assert_equal [ rain, nil ], schedule[:group_classes].first(2).map { _1[:rain] }
    assert_equal [ [ today.id, rain ] ], home.dig(:today, :group_classes).first(1).map { _1.values_at(:id, :rain) }
    assert_equal [ tomorrow.id, "NEA's forecast: no rain" ], home.dig(:today, :next_class).then { [ _1[:id], _1.dig(:rain, :line) ] }
  end

  test "a class without a title is named after its sport, and classes come in start order" do
    make_class("2026-12-17 08:00")
    make_class("2026-12-16 08:00", title: nil)
    assert_equal [ "Tennis group class", "Beginners' clinic" ], schedule[:group_classes].map { _1[:title] }
  end

  test "Schedule keeps a class that ran with students and drops one that started with nobody in it" do
    ran = make_class("2026-12-10 08:00", joined: %i[chloe marcus])
    make_class("2026-12-09 08:00")
    assert_equal [ ran.id ], schedule[:group_classes].map { _1[:id] }
  end

  test "a class that lost its time to another booking, or was cancelled, is not listed" do
    make_class("2026-12-16 08:00", status: "taken")
    make_class("2026-12-17 08:00", status: "cancelled", joined: %i[chloe])
    assert_empty schedule[:group_classes]
    assert_empty home.dig(:today, :group_classes)
  end

  test "classes outside the range, and another coach's, are not listed" do
    make_class("2027-01-04 08:00")
    make_class("2026-12-16 08:00", coach_profile: coach_profiles(:mei))
    assert_empty schedule[:group_classes]
  end

  test "Home lists today's classes with today's lessons" do
    today = make_class("2026-12-12 15:00", joined: %i[chloe])
    make_class("2026-12-13 15:00")
    assert_equal [ [ today.id, "1 of 4 joined" ] ], home.dig(:today, :group_classes).map { _1.values_at(:id, :joined_line) }
  end

  test "a class with a student in it is what is next when it comes before the next lesson" do
    # The next lesson is Priya's on Sun 13 Dec at 8:00 am.
    early = make_class("2026-12-13 06:00", joined: %i[chloe])
    today = home[:today]
    assert_equal [ early.id, "1 of 4 joined" ], today[:next_class].values_at(:id, :joined_line)
    assert_equal "2026-12-13T08:00:00+08:00", today.dig(:next_lesson, :starts_at)
  end

  test "a class nobody has joined, or one after the next lesson, is not what is next" do
    make_class("2026-12-13 06:00")
    make_class("2026-12-13 15:00", joined: %i[chloe])
    assert_nil home.dig(:today, :next_class)
  end

  test "booked this month adds what the students in a class would pay, each after the fee" do
    make_class("2026-12-16 08:00", joined: %i[chloe marcus])
    # Two students at S$60 an hour for 90 minutes: S$90 each, S$85.76 each after the fee.
    assert_equal BOOKED_LESSONS + 2 * 8_576, home.dig(:month, :booked_cents)
  end

  test "booked uses the rate for the number who have joined" do
    make_class("2026-12-16 08:00", joined: %i[chloe marcus priya])
    # Three students at S$50 an hour for 90 minutes: S$75 each.
    assert_equal BOOKED_LESSONS + 3 * Fees.first.coach_receives_cents(7_500), home.dig(:month, :booked_cents)
  end

  test "a class too small to run counts once its last check is behind it, at what the one in it pays" do
    small = make_class("2026-12-17 08:00", joined: %i[chloe])
    booked = ->(at) { Coach::ExpectedEarnings.new(coach, now: t(at)).class_cents(t("2026-12-17 00:00")..t("2026-12-18 00:00")) }
    alone = small.fee.coach_receives_cents(9_000) # S$60 an hour for 90 minutes, the rate for 2

    assert_equal 0, booked.("2026-12-16 19:59")
    small.update!(night_checked_at: t("2026-12-16 20:01"))
    assert_equal alone, booked.("2026-12-16 20:01")

    # A window that closes after 8 pm brings a second check, and until then students can still leave free.
    small.update!(cancellation_window_hours: 2, cancellation_night_before_minute: nil)
    assert_equal 0, booked.("2026-12-17 05:59")
    small.update!(window_checked_at: t("2026-12-17 06:01"))
    assert_equal alone, booked.("2026-12-17 06:01")
  end

  test "a small class made after the check counts at once, and one whose check was missed from its start" do
    made_late = make_class("2026-12-12 18:00", joined: %i[chloe], created_at: t("2026-12-12 08:00"))
    missed = make_class("2026-12-17 08:00", joined: %i[chloe])
    classes = ->(at) { Coach::ExpectedEarnings.new(coach, now: t(at)).classes(t("2026-12-12 00:00")..t("2026-12-18 00:00")).map(&:first) }
    assert_equal [ made_late ], classes.("2026-12-12 08:45")
    assert_equal [], classes.("2026-12-17 07:59")
    assert_equal [ missed ], classes.("2026-12-17 08:00")
  end

  test "booked leaves out an empty class, one too small to run, next month's and one that has ended" do
    make_class("2026-12-16 08:00")
    make_class("2026-12-17 08:00", joined: %i[chloe])
    make_class("2027-01-06 08:00", joined: %i[chloe marcus])
    make_class("2026-12-10 08:00", joined: %i[chloe marcus])
    assert_equal BOOKED_LESSONS, home.dig(:month, :booked_cents)
  end
end
