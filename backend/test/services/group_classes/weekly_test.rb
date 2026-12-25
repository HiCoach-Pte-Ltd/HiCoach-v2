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

  test "students can't book the coach's travel time around it, in a week that is made or not" do
    make_weekly
    [ Date.new(2026, 12, 23), Date.new(2027, 3, 10) ].each do |wednesday|
      free = ->(length) { Coach::FreeSlots.new(coach, date: wednesday, length_minutes: length, now: now, travel_minutes: 15).starts_to_book.select(&:last).map(&:first) }
      assert_equal [ t("#{wednesday} 07:00"), t("#{wednesday} 17:00") ], free.call(30).first(2), "30 min from 7:00 leaves 15 minutes before 8:00"
      assert_equal t("#{wednesday} 17:00"), free.call(60).first, "1 h fits nowhere in the morning, and nothing after the class before 10:00 am"
    end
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

  test "with an end date between two classes, it says the day of its last class" do
    first = make_weekly(ends_on: "2027-01-04")
    assert_equal [ Date.new(2026, 12, 30), "Every Wednesday until Wed 30 Dec 2026" ], first.group_class_series.then { [ _1.last_class_on, _1.repeats_line ] }
    assert_equal [ "Until", "Wed 30 Dec 2026" ], GroupClasses::Page.new(first, nil, now: now).rows[2]
    assert_equal "Every Wednesday", make_weekly(starts_at: "2026-12-16T11:00:00+08:00").group_class_series.repeats_line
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
    [ "2026-12-15", "next year", "9" * 200 ].each do |ends_on|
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

  # The people the form names before a weekly class is made are the ones told their time is taken after.
  test "the form names everyone whose request the class then declines, and nobody else" do
    [ { starts_at: "2026-12-30T08:00:00+08:00", duration_minutes: 90 },   # Marcus asked for 30 Dec
      { starts_at: "2026-12-16T19:00:00+08:00", duration_minutes: 60 },   # Sarah Koh asked for Wednesdays
      { starts_at: "2027-01-06T19:00:00+08:00", duration_minutes: 60 },   # Sarah has weeks before it
      { starts_at: "2026-12-30T08:00:00+08:00", duration_minutes: 90, ends_on: "2026-12-30" },
      { starts_at: "2026-12-20T09:00:00+08:00", duration_minutes: 60 },   # Lisa asked to move a lesson to 20 Dec
      { starts_at: "2026-12-30T10:00:00+08:00", duration_minutes: 60 } ].each do |time|
      GroupClass.transaction do
        create_request(learner: :marcus, starts_at: t("2026-12-30 08:00"), ends_at: t("2026-12-30 09:00"))
        create_request(learner: :priya, starts_at: t("2027-01-13 08:00"), ends_at: t("2027-01-13 09:00"))   # past the 4 weeks made
        RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:lisa), scope: "this_lesson",
                                  new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"), created_at: now)
        params = ActionController::Parameters.new(time.merge(repeats: true))
        form = GroupClasses::Form.time(coach, params, now: now)
        warned = LessonLinks::Check.new(form, until_date: GroupClasses::Form.ends_on(params, form), noun: "class").call[:warnings].grep(/asked for/)
        before = Notification.ids
        make_weekly(**time)
        told = Notification.where.not(id: before).where(kind: "time_taken").includes(:user).map { _1.user.name }.uniq

        assert_equal told.any? ? 1 : 0, warned.size, time.inspect
        told.each { |name| assert_includes warned.first, name }
        assert_not_includes warned.first.to_s, users(:priya).name
        raise ActiveRecord::Rollback
      end
    end
  end

  test "a first class far ahead is made at once, and the weeks after it are held" do
    first = make_weekly(starts_at: "2027-03-10T08:00:00+08:00")
    series = first.group_class_series
    assert_equal [ "10 Mar 08:00" ], starts(series)
    assert_equal Date.new(2027, 3, 10), series.weeks_created_until
    assert held?("2027-03-17 08:00", "2027-03-17 09:30")
    assert_not held?("2027-03-03 08:00", "2027-03-03 09:30"), "before its first class"
  end

  # Nothing else weekly can share a weekly class's time (spec, 8 Dec 2026): it is refused, or when
  # the class's first date is still ahead it runs in the weeks before and stops there.
  HELD_BY_CLASS = "Your weekly class Beginners' clinic has this time every Wednesday. Another weekly lesson or class can't take it.".freeze

  # A weekly lesson request like Sarah Koh's (Wednesdays 7:00 pm from 16 Dec), asked for just now.
  def weekly_request(**attributes)
    recurring_series(:sarah_koh_wednesdays).dup.tap do |series|
      series.update!({ learner: learners(:marcus), payer: users(:marcus), status: "waiting_for_coach", created_at: now }.merge(attributes))
    end
  end

  test "a parent reads whose weekly lesson stops for the class" do
    make_weekly(starts_at: "2027-03-10T19:30:00+08:00", duration_minutes: 60)
    Requests::AcceptSeries.new(coach, weekly_request(learner: learners(:chloe), payer: users(:lisa)), now: now).call
    assert_match(/\AChloe's weekly lesson runs from Wed 16 Dec to Wed 3 Mar/, Notification.find_by!(user: users(:lisa), kind: "series_accepted").data["line"])
  end

  test "a weekly lesson request can't be accepted at a weekly class's time: refused, naming the class" do
    make_weekly(starts_at: "2026-12-16T19:00:00+08:00", duration_minutes: 60)
    assert_equal "declined", recurring_series(:sarah_koh_wednesdays).reload.status, "the request waiting when the class was made"

    later = weekly_request
    error = assert_raises(Requests::Refused) { Requests::AcceptSeries.new(coach, later, now: now).call }
    assert_equal [ "held_by_class", 409, HELD_BY_CLASS ], [ error.code, error.http_status, error.message ]
    assert_equal [ "waiting_for_coach", 0 ], [ later.reload.status, later.lessons.count ]
  end

  test "a weekly lesson accepted where a weekly class starts later runs until the week before it, and says so" do
    make_weekly(starts_at: "2027-03-10T19:30:00+08:00", duration_minutes: 60)   # Wednesdays 7:30 pm from 10 Mar
    assert_equal "waiting_for_coach", recurring_series(:sarah_koh_wednesdays).reload.status, "a request with room before the class stays"
    request = weekly_request                                                    # Wednesdays 7:00 pm from 16 Dec
    result = Requests::AcceptSeries.new(coach, request, now: now).call

    series = request.reload
    assert_equal [ "active", Date.new(2027, 3, 3) ], [ series.status, series.ends_on ]
    ending = result.ending
    assert_equal [ t("2026-12-16 19:00"), t("2027-03-03 19:00"), t("2027-03-10 19:00"), "Beginners' clinic" ],
                 [ ending.first_at, ending.last_at, ending.class_from, ending.class_series.title ]
    assert_equal 12 - result.skipped_dates.size, ending.lessons   # 16 Dec to 3 Mar is 12 Wednesdays
    assert_equal "Marcus's weekly lesson runs from Wed 16 Dec to Wed 3 Mar, #{ending.lessons} lessons. It stops there because "                  "your weekly class Beginners' clinic has this time from Wed 10 Mar.",
                 Copy.series_ends("Marcus's weekly lesson", ending)

    told = Notification.find_by!(user: users(:marcus), kind: "series_accepted", recurring_series: series).data
    assert_equal [ "2027-03-03T19:00:00+08:00", ending.lessons, "2027-03-10T19:00:00+08:00" ], told.values_at("last_at", "lessons", "class_from")
    assert_equal "Your weekly lesson runs from Wed 16 Dec to Wed 3 Mar, #{ending.lessons} lessons. It stops there because "                  "Daniel's weekly class Beginners' clinic has this time from Wed 10 Mar.", told["line"]

    # It holds its time up to its last week and no further, and has no week after it.
    assert_equal series, Series::Holds.holder(coach, t("2027-03-03 19:00"), t("2027-03-03 20:00"))
    assert_nil Series::Holds.holder(coach, t("2027-03-10 19:00"), t("2027-03-10 20:00"))
    assert_empty Series::Occurrences.new(series).between(t("2027-03-04 00:00"), t("2027-06-01 00:00"))
    assert_nil Series::Occurrences.new(series).for_usual(t("2027-03-10 19:00"))
  end

  test "with fewer than two weeks before the class, or at another time: refused, or accepted with no end" do
    make_weekly(starts_at: "2026-12-23T19:30:00+08:00", duration_minutes: 60)
    error = assert_raises(Requests::Refused) { Requests::AcceptSeries.new(coach, weekly_request, now: now).call }
    assert_equal [ "held_by_class", HELD_BY_CLASS ], [ error.code, error.message ]

    other_time = weekly_request(start_minute: 17 * 60)
    result = Requests::AcceptSeries.new(coach, other_time, now: now).call
    assert_equal [ "active", nil, nil ], [ result.series.status, result.series.ends_on, result.ending ]
  end

  test "a weekly lesson that has ended is marked ended once its last lesson is over" do
    make_weekly(starts_at: "2027-01-13T19:30:00+08:00", duration_minutes: 60)
    series = Requests::AcceptSeries.new(coach, weekly_request, now: now).call.series
    assert_equal Date.new(2027, 1, 6), series.ends_on

    travel_to(t("2027-01-06 03:17")) { ExtendSeriesJob.perform_now }
    assert_equal "active", series.reload.status, "its last lesson is still to come"
    travel_to(t("2027-01-07 03:17")) { ExtendSeriesJob.perform_now }
    assert_equal "ended", series.reload.status
    assert_nil series.lessons.where("starts_at > ?", t("2027-01-07 00:00")).first
  end

  test "a second weekly class before one that starts later ends the week before it, or on its own end date" do
    make_weekly(starts_at: "2027-03-10T08:00:00+08:00")
    short = make_weekly(ends_on: "2026-12-30", title: "Short clinic").group_class_series
    assert_equal Date.new(2026, 12, 30), short.ends_on, "its own end date is sooner"

    time = { starts_at: "2027-01-06T08:00:00+08:00", duration_minutes: 90, repeats: true }
    check = LessonLinks::Check.new(GroupClasses::Form.time(coach, ActionController::Parameters.new(time), now: now), noun: "class").call
    assert_equal [ nil, "2027-03-03" ], check.values_at(:refusal, :ends_on)
    assert_includes check[:warnings], "This weekly class runs from Wed 6 Jan to Wed 3 Mar, 9 classes. It stops there because "                                       "your weekly class Beginners' clinic has this time from Wed 10 Mar."

    winter = make_weekly(starts_at: time[:starts_at], title: "Winter clinic").group_class_series
    assert_equal [ Date.new(2027, 3, 3), "Every Wednesday until Wed 3 Mar 2027" ], [ winter.ends_on, winter.repeats_line ]
  end

  test "a second weekly class can't be made where a weekly class is; a one-off class there is just taken" do
    make_weekly
    [ "2026-12-16T08:00:00+08:00", "2026-12-23T09:00:00+08:00", "2027-03-10T07:00:00+08:00" ].each do |starts_at|
      error = assert_raises(Requests::Refused) { make_weekly(starts_at: starts_at, title: "Advanced") }
      assert_equal [ "held_by_class", HELD_BY_CLASS ], [ error.code, error.message ]
    end
    assert_equal "time_taken", assert_raises(Requests::Refused) { make_weekly(starts_at: "2026-12-23T09:00:00+08:00", repeats: false) }.code
    assert_equal 1, GroupClassSeries.count
  end

  test "a weekly class that ends leaves its time to another weekly class afterwards" do
    make_weekly(ends_on: "2026-12-30")
    assert_equal "held_by_class", assert_raises(Requests::Refused) { make_weekly(starts_at: "2026-12-30T08:00:00+08:00") }.code
    assert_equal t("2027-01-06 08:00"), make_weekly(starts_at: "2027-01-06T08:00:00+08:00").starts_at
  end

  # Chloe's Saturdays 11:00 am to Sundays 9:00 am, where a weekly class runs from Sun 20 Dec.
  test "a weekly lesson can't be moved for good onto a weekly class's time" do
    make_weekly(starts_at: "2026-12-20T09:00:00+08:00", duration_minutes: 60)
    error = assert_raises(Requests::Refused) do
      Reschedules::Propose.new(coach, lessons(:chloe_today), starts_at: t("2026-12-13 09:00"), scope: "all_later", until_on: nil,
                                                             weeks: [], now: now).call
    end
    assert_equal "slot_not_offered", error.code
  end

  test "a change to a weekly lesson is refused when a weekly class has come to have its new time" do
    lesson = lessons(:chloe_today)
    request = Reschedules::Propose.new(coach, lesson, starts_at: t("2026-12-13 09:00"), scope: "all_later", until_on: nil, weeks: [],
                                                      now: now).call
    make_weekly(starts_at: "2026-12-20T09:00:00+08:00", duration_minutes: 60, title: "Sunday clinic")
    error = assert_raises(Requests::Refused) { Reschedules::Answer.new(request, by: lesson.payer, accept: true, now: now).call }
    assert_equal [ "held_by_class", "Your weekly class Sunday clinic has this time every Sunday. Another weekly lesson or class can't take it." ],
                 [ error.code, error.message ]
    assert_equal [ t("2026-12-12 11:00"), "waiting" ], [ lesson.reload.starts_at, request.reload.status ]
  end

  test "the daily job makes the next week with every member in it, once, and tells them of a holiday week" do
    series = make_weekly.group_class_series
    GroupClassMember.create!(group_class_series: series, learner: learners(:chloe), payer: users(:lisa))
    CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2027, 1, 20), ends_on: Date.new(2027, 1, 20))

    travel_to(t("2026-12-20 03:23")) { 2.times { ExtendWeeklyClassesJob.perform_now } }
    assert_equal [ "16 Dec 08:00", "23 Dec 08:00", "30 Dec 08:00", "6 Jan 08:00", "13 Jan 08:00" ], starts(series)
    week = series.group_classes.find_by!(starts_at: t("2027-01-13 08:00"))
    assert_equal [ [ learners(:chloe).id, users(:lisa).id ] ], week.places.confirmed.pluck(:learner_id, :payer_id)
    assert_equal Date.new(2027, 1, 16), series.reload.weeks_created_until

    travel_to(t("2026-12-27 03:23")) { ExtendWeeklyClassesJob.perform_now }
    away = series.group_classes.where.not(status: "open").sole
    assert_equal [ 5, t("2027-01-20 08:00"), "holiday" ], [ series.group_classes.where(status: "open").count, away.starts_at, away.cancelled_reason ]
    assert_not held?("2027-01-20 08:00", "2027-01-20 09:30"), "nobody comes that week, so its time is free"
    told = -> { Notification.where(user: users(:lisa), kind: "class_cancelled").map { Push::Words.for(_1).body } }
    travel_to(t("2026-12-27 03:24")) do
      assert_equal [ "Chloe's class, Beginners' clinic, is cancelled on Wed 20 Jan, 8:00 am. Daniel is away then. Nobody is charged. " \
                     "The class is back on Wed 27 Jan, 8:00 am." ], told.call
    end
    assert_equal 0, PenaltyPoint.where(coach_profile: coach).count

    travel_to(t("2026-12-28 03:23")) { ExtendWeeklyClassesJob.perform_now }
    assert_equal 1, told.call.size
    assert held?("2027-01-27 08:00", "2027-01-27 09:30")
  end

  test "a week off that nobody comes to is only skipped" do
    series = make_weekly.group_class_series
    CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2027, 1, 13), ends_on: Date.new(2027, 1, 13))
    travel_to(t("2026-12-27 03:23")) { ExtendWeeklyClassesJob.perform_now }
    assert_equal [ "16 Dec 08:00", "23 Dec 08:00", "30 Dec 08:00", "6 Jan 08:00", "20 Jan 08:00" ], starts(series)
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
