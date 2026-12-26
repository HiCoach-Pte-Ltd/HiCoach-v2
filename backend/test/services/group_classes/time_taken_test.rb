require "test_helper"

# A one-off class nobody is in closes whatever takes its time, also where no request is accepted: the daily jobs' new
# weeks, a lesson that is back on after a holiday, and a weekly lesson staff make longer. The coach is told once.
class GroupClasses::TimeTakenTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am.
  setup { travel_to t("2026-12-12 08:45") }

  def coach = coach_profiles(:daniel)

  def class_at(text)
    GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t(text), ends_at: t(text) + 1.hour, title: "Clinic", capacity: 4, min_students: 1,
                       location_name: "Kallang Tennis Centre", cancellation_window_hours: 24, rates: [ { "students" => 1, "hourly_rate_cents" => 6000 } ])
  end

  # The class at that time closes, and the one straight after it stays open.
  def assert_closes(text)
    empty, next_to_it = class_at(text), class_at((t(text) + 1.hour).strftime("%F %H:%M"))
    yield
    assert_equal %w[taken open], [ empty, next_to_it ].map { _1.reload.status }
    told = Notification.where(kind: "class_taken").sole
    assert_equal [ coach.user, empty.id ], [ told.user, told.data["group_class_id"] ]
  end

  test "the daily job makes a weekly lesson's new week there" do
    assert_closes("2027-01-04 19:00") { 2.times { ExtendSeriesJob.perform_now } }
    assert Lesson.exists?(recurring_series: recurring_series(:ravi_mondays), starts_at: t("2027-01-04 19:00"), status: "confirmed")
  end

  test "the daily job makes a weekly class's new week there" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    weekly = GroupClasses::Create.new(coach, ActionController::Parameters.new(
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre", capacity: 4,
      min_students: 1, title: "Drills", rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } }
    ), now: Time.current).call.group_class_series
    travel_to t("2026-12-17 03:23")
    assert_closes("2027-01-13 08:00") { 2.times { ExtendWeeklyClassesJob.perform_now } }
    assert_equal "open", weekly.group_classes.find_by!(starts_at: t("2027-01-13 08:00")).status
  end

  test "the coach takes a holiday away, and the weekly lesson it cancelled is back on there" do
    days = Date.new(2026, 12, 14)
    Holidays::Set.new(coach, starts_on: days, ends_on: days, now: Time.current).call
    assert_equal "cancelled", lessons(:ravi_nair_dec_14).reload.status
    assert_closes("2026-12-14 19:00") { Holidays::Change.new(CoachHoliday.find_by!(coach_profile: coach, starts_on: days), now: Time.current).call }
    assert_equal "confirmed", lessons(:ravi_nair_dec_14).reload.status
  end

  test "a student takes a holiday away, and the weekly lesson is back on there" do
    dec_19 = Date.new(2026, 12, 19)
    holiday = StudentHolidays::Set.new(users(:lisa), learners: [ learners(:chloe) ], starts_on: dec_19, ends_on: dec_19, now: Time.current).call.sole
    assert_equal "cancelled", lessons(:chloe_dec_19).reload.status
    assert_closes("2026-12-19 11:00") { StudentHolidays::Change.new(holiday, by: users(:lisa), now: Time.current).call }
    assert_equal "confirmed", lessons(:chloe_dec_19).reload.status
  end

  test "staff make a weekly lesson longer, into the class's time in a later week" do
    assert_closes("2027-01-02 12:00") do
      Admin::ChangeLesson.call(lessons(:chloe_dec_19), by: users(:daniel), now: Time.current, reason: "Both agreed", minutes: 90, scope: "all_later")
    end
  end

  test "whoever left the class late pays nothing once a lesson that is back on has its time" do
    days = Date.new(2026, 12, 14)
    Holidays::Set.new(coach, starts_on: days, ends_on: days, now: Time.current).call
    late = class_at("2026-12-14 19:00").places.create!(learner: learners(:marcus), payer: users(:marcus), status: "cancelled",
                                                       cancelled_at: Time.current, late_charge_cents: 6000)
    Holidays::Change.new(CoachHoliday.find_by!(coach_profile: coach, starts_on: days), now: Time.current).call
    assert_equal [ "taken", nil ], [ late.group_class.reload.status, late.reload.late_charge_cents ]
    assert_equal 1, Notification.where(user: users(:marcus), kind: "class_place_taken").count
  end
end
