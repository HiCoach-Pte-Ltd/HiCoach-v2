require "test_helper"

# Nothing else weekly takes the time of a student's weekly lesson, also when that lesson's first week is free (spec,
# "Weekly classes"). Sat 12 Dec 2026, 8:45 am: Marcus has a weekly lesson with Daniel on Wednesdays at 8:00 am, and
# has cancelled the one on 16 Dec. The lessons of 23 and 30 Dec and 6 Jan are made.
class LessonLinks::WeeklyOverWeeklyTest < ActiveSupport::TestCase
  SENTENCE = "Marcus Tan has a weekly lesson at this time, Wednesdays at 8:00 am. Another weekly lesson or class can't take it unless you " \
             "move or cancel Marcus's weekly lesson first.".freeze

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def tennis = sports(:tennis)

  setup do
    CoachSport.create!(coach_profile: coach, sport: tennis, hourly_rate_cents: 8000, class_rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    @weekly = weekly(:marcus)
    Lessons::CancelByStudent.new(users(:marcus), @weekly.lessons.order(:starts_at).first, scope: "this_lesson", now: now).call
  end

  def weekly(person, **attributes)
    series = RecurringSeries.create!({ coach_profile: coach, sport: tennis, learner: learners(person), payer: users(person), weekday: 3, start_minute: 480,
                                       duration_minutes: 60, starts_on: Date.new(2026, 12, 16), rate_cents: 8000, cancellation_window_hours: 24,
                                       status: "active" }.merge(attributes))
    Series::Extend.new(series, now: now).call if series.status == "active"
    series
  end

  def class_params(**overrides)
    ActionController::Parameters.new({ starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
                                       capacity: 4, min_students: 1, rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }.merge(overrides))
  end

  def link_params(**overrides)
    ActionController::Parameters.new({ student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id }, starts_at: "2026-12-16T08:00:00+08:00",
                                       duration_minutes: 60, repeats: true, place_chosen_by: "coach", location_name: "Condo court", court_booker: "student" }.merge(overrides))
  end

  def make_class(**overrides) = GroupClasses::Create.new(coach, class_params(**overrides), now: now).call

  def assert_held(message = SENTENCE, &)
    error = nil
    assert_no_difference([ "GroupClassSeries.count", "LessonLink.count", "Lesson.count", "Notification.count" ]) { error = assert_raises(Requests::Refused, &) }
    assert_equal [ "held_by_series", message ], [ error.code, error.message ]
  end

  # The months after: the daily jobs, in the order that was worst for the student, make every week of Marcus's.
  def assert_keeps_his_weeks
    (0..8).each do |week|
      at = now + week.weeks
      GroupClassSeries.where(status: "active").find_each { GroupClasses::ExtendWeekly.new(_1, now: at).call }
      Series::Extend.new(@weekly, now: at).call
    end
    assert_empty @weekly.series_weeks.reload.where(status: "skipped")
    assert_equal 11, @weekly.lessons.where(status: "confirmed").count
  end

  test "a weekly class the coach makes is refused, naming the student and the time" do
    assert_held { make_class }
    assert_held { make_class(starts_at: "2026-12-16T08:30:00+08:00") }
    assert_keeps_his_weeks
  end

  test "a weekly class a student asks for can't be accepted, and still waits" do
    request = weekly(:priya, status: "waiting_for_coach", class_rates: { "1" => 8000, "2" => 6000, "3" => 5000, "4" => 5500 }, location_name: "Kallang Tennis Centre")
    assert_held { Requests::AcceptSeries.new(coach, request, now: now).call }
    assert_equal "waiting_for_coach", request.reload.status
    assert_keeps_his_weeks
  end

  test "a weekly lesson a student asks for can't be accepted, in the same words" do
    request = weekly(:priya, status: "waiting_for_coach")
    assert_held { Requests::AcceptSeries.new(coach, request, now: now).call }
  end

  test "a weekly lesson link isn't sent, and a weekly lesson isn't booked as confirmed" do
    assert_equal({ code: "held_by_series", message: SENTENCE }, LessonLinks::Check.for_params(coach, link_params, now: now)[:refusal])
    assert_held { LessonLinks::Create.new(coach, link_params, now: now).call }
    give_credit(users(:lisa), 600)
    assert_held { Lessons::BookConfirmed.new(coach, link_params, now: now).call }
  end

  test "the free week can still be had once, and the hour after it every week" do
    assert_nil LessonLinks::Check.for_params(coach, link_params(repeats: false), now: now)[:refusal]
    make_class(repeats: false)
    make_class(starts_at: "2026-12-16T09:00:00+08:00")
    assert_keeps_his_weeks
  end

  test "once the weekly lesson has ended, or is cancelled, its time is free for a class" do
    @weekly.update!(ends_on: Date.new(2027, 1, 6))
    assert_nil LessonLinks::Check.new(GroupClasses::Form.new(coach, class_params, now: now).time, noun: "class").refusal
    @weekly.update!(ends_on: nil, status: "cancelled")
    make_class
  end

  test "a weekly lesson moved onto the time for a few weeks stops a class there, and only skips those weeks of a weekly lesson" do
    @weekly.series_periods.create!(from_on: Date.new(2027, 2, 3), until_on: Date.new(2027, 2, 17), offset_minutes: 180)
    assert_held("Marcus Tan's weekly lesson holds this time. Move or cancel that week's lesson first.") { make_class(starts_at: "2026-12-16T11:00:00+08:00") }
    assert_nil LessonLinks::Check.for_params(coach, link_params(starts_at: "2026-12-16T11:00:00+08:00"), now: now)[:refusal]
    make_class(starts_at: "2026-12-16T11:00:00+08:00", ends_on: "2027-01-27")
  end

  test "a weekly lesson that starts later, or ends in a while, stops a class that would run then" do
    @weekly.update!(status: "cancelled")
    weekly(:priya, starts_on: Date.new(2027, 2, 3))
    assert_held(SENTENCE.gsub("Marcus Tan", "Priya Lim").gsub("Marcus", "Priya")) { make_class }
    make_class(ends_on: "2027-01-27")

    ends = weekly(:sarah_koh, weekday: 4, starts_on: Date.new(2026, 12, 24), ends_on: Date.new(2027, 1, 28))
    assert_held("#{ends.learner.name}'s weekly lesson holds this time. Move or cancel that week's lesson first.") { make_class(starts_at: "2026-12-17T08:00:00+08:00") }
  end

  test "a weekly lesson moved away for good leaves its time to a class, and takes its new one" do
    @weekly.lessons.where(status: "confirmed").find_each { _1.move_to!(_1.starts_at + 3.hours, _1.ends_at + 3.hours, by: users(:daniel)) }
    @weekly.series_periods.create!(from_on: Date.new(2026, 12, 23), offset_minutes: 180)
    assert_held(SENTENCE.sub("8:00 am", "11:00 am")) { make_class(starts_at: "2026-12-16T11:00:00+08:00") }
    make_class
  end

  # Made before this rule was kept: nothing is moved by itself, and the student isn't charged for a week the class takes.
  test "a class and a weekly lesson that clash already stay as they are, until one of them is cancelled" do
    GroupClassSeries.create!(coach_profile: coach, sport: tennis, weekday: 3, start_minute: 480, duration_minutes: 60, starts_on: Date.new(2026, 12, 16),
                             weeks_created_until: Date.new(2027, 1, 8), capacity: 4, min_students: 1, location_name: "Kallang Tennis Centre",
                             rates: { "1" => 8000, "2" => 6000, "3" => 5000, "4" => 5500 }, cancellation_window_hours: 24)
    Series::Extend.new(@weekly, now: t("2026-12-19 08:45")).call
    assert_equal [ "active", 3 ], [ @weekly.reload.status, @weekly.lessons.where(status: "confirmed").count ]
    assert_equal [ [ t("2027-01-13 08:00"), "taken" ] ], @weekly.series_weeks.pluck(:usual_starts_at, :reason)
    assert_equal 1, Notification.where(user: users(:marcus), kind: "week_skipped").count

    GroupClassSeries.sole.update!(status: "cancelled")
    Series::Extend.new(@weekly, now: t("2026-12-26 08:45")).call
    assert @weekly.lessons.exists?(starts_at: t("2027-01-20 08:00"), status: "confirmed")
  end
end
