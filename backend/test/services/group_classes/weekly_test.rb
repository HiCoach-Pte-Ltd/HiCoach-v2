require "test_helper"
require "fugit"

# Weekly group classes (spec, "Weekly classes", 8 Dec 2026): a class that runs every week, holds its
# time from the day it is made, and has its weeks made 4 weeks ahead.
class GroupClasses::WeeklyTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  # A 90-minute class every Wednesday at 8:00 am from 16 Dec, for up to 4, needing 2. Returns its
  # first week's class.
  def make_weekly(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
  end

  def starts(series) = series.group_classes.order(:starts_at).map { _1.starts_at.in_time_zone.strftime("%-d %b %H:%M") }

  def held?(from, to) = Requests::TimeCheck.class_at?(coach, t(from), t(to))

  test "a weekly class makes its first 4 weeks and answers the first" do
    first = make_weekly
    series = first.group_class_series
    assert_equal t("2026-12-16 08:00"), first.starts_at
    assert_equal [ 3, 480, 90, Date.new(2026, 12, 16), nil, "active", Date.new(2027, 1, 8) ],
                 [ series.weekday, series.start_minute, series.duration_minutes, series.starts_on, series.ends_on, series.status,
                   series.weeks_created_until ]
    assert_equal [ "16 Dec 08:00", "23 Dec 08:00", "30 Dec 08:00", "6 Jan 08:00" ], starts(series)
    series.group_classes.each do |week|
      assert_equal [ "open", 4, 2, "Beginners' clinic", "Kallang Tennis Centre", 90, { "2" => 6000, "3" => 5000, "4" => 5500 } ],
                   [ week.status, week.capacity, week.min_students, week.title, week.location_name, week.duration_minutes, week.rates ]
      assert_equal "https://hicoach.app/g/#{series.display_code}", week.url
    end
    assert_equal "Every Wednesday", series.repeats_line
  end

  test "it holds its time every week from the day it is made, with nobody in it" do
    make_weekly
    assert held?("2026-12-23 09:00", "2026-12-23 10:00"), "a week that is made"
    assert held?("2027-03-10 07:00", "2027-03-10 08:30"), "a week not made yet"
    assert_not held?("2027-03-10 09:30", "2027-03-10 10:30"), "after the class that day"
    assert_not held?("2027-03-09 08:00", "2027-03-09 09:30"), "another weekday"

    error = assert_raises(Requests::Refused) do
      Requests::TimeCheck.refuse_unless_free!(coach, t("2027-03-10 08:00"), t("2027-03-10 09:00"))
    end
    assert_equal "time_taken", error.code

    slots = Coach::FreeSlots.new(coach, date: Date.new(2027, 3, 10), length_minutes: 60, now: now)
    assert_not slots.free?(t("2027-03-10 08:00"), t("2027-03-10 09:00"))
    taken = slots.call[:slots].find { _1[:starts_at] == "2027-03-10T08:00:00+08:00" }
    assert_equal [ "lesson", "Beginners' clinic" ], taken.values_at(:state, :learner_name) if taken
  end

  test "an empty weekly class shows in the Schedule and adds nothing to Home" do
    home = -> { Coach::HomeSummary.new(coach, now: now).call }
    before = home.call
    first = make_weekly
    assert_equal before, home.call

    cards = GroupClasses::Card.between(coach, t("2026-12-14 00:00"), t("2026-12-28 00:00"), now: now)
    assert_equal [ [ first.id, 0, true ], [ first.group_class_series.group_classes.order(:starts_at).second.id, 0, true ] ],
                 cards.map { _1.values_at(:id, :joined, :weekly) }
  end

  test "with an end date it stops there: no later week is made or held" do
    series = make_weekly(ends_on: "2026-12-30").group_class_series
    assert_equal [ "16 Dec 08:00", "23 Dec 08:00", "30 Dec 08:00" ], starts(series)
    assert_equal "Every Wednesday until Wed 30 Dec 2026", series.repeats_line
    assert_not held?("2027-01-06 08:00", "2027-01-06 09:30")
    assert_not held?("2027-03-10 08:00", "2027-03-10 09:30")

    travel_to(t("2026-12-31 03:23")) { ExtendWeeklyClassesJob.perform_now }
    assert_equal "ended", series.reload.status
    assert_equal 3, series.group_classes.count
  end

  test "an end date past the weeks made holds up to it" do
    make_weekly(ends_on: "2027-03-10")
    assert held?("2027-03-10 08:00", "2027-03-10 09:30")
    assert_not held?("2027-03-17 08:00", "2027-03-17 09:30")
  end

  test "an end date before the first class, or one that is no date, is refused" do
    [ "2026-12-15", "next year" ].each do |ends_on|
      error = assert_raises(Requests::Refused) { make_weekly(ends_on: ends_on) }
      assert_equal [ "class_ends_on", 422 ], [ error.code, error.http_status ]
    end
    assert_equal 0, GroupClassSeries.count
  end

  test "a later week that is taken when the class is made is skipped, and holds nothing" do
    create_confirmed(learner: :marcus, starts_at: t("2026-12-23 09:00"), ends_at: t("2026-12-23 10:00"))
    series = make_weekly.group_class_series
    assert_equal [ "16 Dec 08:00", "30 Dec 08:00", "6 Jan 08:00" ], starts(series)
    assert_not held?("2026-12-23 08:00", "2026-12-23 09:00")
  end

  test "the first week must be free" do
    create_confirmed(learner: :marcus, starts_at: t("2026-12-16 09:00"), ends_at: t("2026-12-16 10:00"))
    error = assert_raises(Requests::Refused) { make_weekly }
    assert_equal "time_taken", error.code
    assert_equal [ 0, 0 ], [ GroupClassSeries.count, GroupClass.count ]
  end

  test "a request waiting for one of its weeks is declined when the class is made" do
    waiting = create_request(learner: :marcus, starts_at: t("2026-12-30 08:00"), ends_at: t("2026-12-30 09:00"))
    elsewhere = create_request(learner: :priya, starts_at: t("2026-12-30 10:00"), ends_at: t("2026-12-30 11:00"))
    make_weekly
    assert_equal "declined", waiting.reload.status
    assert_equal "waiting_for_coach", elsewhere.reload.status
  end

  test "a first class far ahead is made at once, and the weeks after it are held" do
    first = make_weekly(starts_at: "2027-03-10T08:00:00+08:00")
    series = first.group_class_series
    assert_equal [ "10 Mar 08:00" ], starts(series)
    assert_equal Date.new(2027, 3, 10), series.weeks_created_until
    assert held?("2027-03-17 08:00", "2027-03-17 09:30")
    assert_not held?("2027-03-03 08:00", "2027-03-03 09:30"), "before its first class"
  end

  test "the daily job makes the next week with every member in it, once, and skips a holiday week" do
    series = make_weekly.group_class_series
    GroupClassMember.create!(group_class_series: series, learner: learners(:chloe), payer: users(:lisa))
    CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2027, 1, 20), ends_on: Date.new(2027, 1, 20))

    travel_to(t("2026-12-20 03:23")) { 2.times { ExtendWeeklyClassesJob.perform_now } }
    assert_equal [ "16 Dec 08:00", "23 Dec 08:00", "30 Dec 08:00", "6 Jan 08:00", "13 Jan 08:00" ], starts(series)
    week = series.group_classes.find_by!(starts_at: t("2027-01-13 08:00"))
    assert_equal [ [ learners(:chloe).id, users(:lisa).id ] ], week.places.confirmed.pluck(:learner_id, :payer_id)
    assert_equal Date.new(2027, 1, 16), series.reload.weeks_created_until

    travel_to(t("2026-12-27 03:23")) { ExtendWeeklyClassesJob.perform_now }
    assert_equal 5, series.group_classes.count
    assert_not held?("2027-01-20 08:00", "2027-01-20 09:30"), "the holiday week was skipped"
    assert held?("2027-01-27 08:00", "2027-01-27 09:30")
  end

  test "the job runs daily at 3:23 am Singapore time in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      task = config.fetch(env).fetch("extend_weekly_classes")
      assert_equal "ExtendWeeklyClassesJob", task["class"]
      next_run = Fugit.parse(task["schedule"]).next_time(t("2026-12-15 03:24")).to_t
      assert_equal t("2026-12-16 03:23"), next_run.in_time_zone
    end
  end
end
