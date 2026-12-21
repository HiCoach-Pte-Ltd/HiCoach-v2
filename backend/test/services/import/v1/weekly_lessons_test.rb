require "test_helper"
require "support/v1_database"

# Given the made-up v1 weekly lessons (test/support/v1/weekly.rb), the weekly lessons v2 holds after the import.
class Import::V1::WeeklyLessonsTest < ActiveSupport::TestCase
  include V1Database::Connected

  # Monday 1 Mar 2027, noon in Singapore.
  NOW = Time.utc(2027, 3, 1, 4)

  def import(**options) = travel_to(NOW) { Import::V1::Run.call(write: true, **options) }

  def where(name) = V1Import.find_by!(v1_table: "recurring_lessons", v1_id: V1Database.id("weekly-#{name}"))

  def series(name) = RecurringSeries.find(where(name).v2_id)

  test "a weekly lesson moves on its Singapore weekday and time, the full length of its slots" do
    import

    lisa = series(:daniel_lisa)
    assert_equal [ 2, 10 * 60, 120 ], [ lisa.weekday, lisa.start_minute, lisa.duration_minutes ]
    assert_equal Date.new(2027, 1, 5), lisa.starts_on
    assert_equal "active", lisa.status
    assert_equal moved(:lisa), lisa.payer
    assert_equal moved(:lisa), lisa.learner.user
    assert_equal moved(:daniel).coach_profile, lisa.coach_profile
    assert_equal "Tennis", lisa.sport.name
  end

  test "it takes the coach's rate now, v1's one cancellation window and the student's default address" do
    import

    lisa = series(:daniel_lisa)
    assert_equal 8000, lisa.rate_cents
    assert_equal 12, lisa.cancellation_window_hours
    assert_nil lisa.cancellation_night_before_minute
    assert_equal "Bishan Park, court 3", lisa.location_name
    assert_equal "student", lisa.court_booker
  end

  test "a weekly lesson whose only booking still waits for the coach moves waiting for the coach" do
    report = import

    chloe = series(:chloe_waiting)
    assert_equal "waiting_for_coach", chloe.status
    assert_equal [ 4, 18 * 60 + 30, 60 ], [ chloe.weekday, chloe.start_minute, chloe.duration_minutes ]
    assert_equal({ "waiting_for_coach" => 1 }, report.tables["recurring_lessons"].notes)
  end

  test "a weekly lesson with no week booked for months moves as a live weekly lesson, like the others" do
    import

    assert_equal "active", series(:daniel_priya).status
    assert_equal [ 6, 9 * 60 ], [ series(:daniel_priya).weekday, series(:daniel_priya).start_minute ]
  end

  test "the ones a person must check with the coach are set aside, each with its reason" do
    import

    { stopped: "next_time_in_the_past", early: "crosses_8am_singapore", gap: "slots_not_back_to_back",
      declined: "first_booking_never_accepted", moved_day: "latest_booking_off_pattern" }.each do |name, reason|
      assert_equal reason, where(name).skip_reason, name
      assert_nil where(name).v2_id
    end
  end

  test "weekly lessons of a switched-off coach or student are left out, so v2 never books them" do
    import

    assert_equal "account_switched_off", where(:daniel_alex).skip_reason
    assert_equal "account_switched_off", where(:marcus_lisa).skip_reason
    assert_not RecurringSeries.exists?(coach_profile: moved(:inactive).coach_profile)
    assert_not RecurringSeries.exists?(payer: moved(:switched_off))
  end

  test "every v1 weekly lesson is moved or left out for a reason, and the counts add up" do
    report = import

    weekly = report.tables["recurring_lessons"]
    assert_equal 3, weekly.written
    assert_equal 3, RecurringSeries.where(id: V1Import.where(v2_table: "recurring_series").select(:v2_id)).count
    assert_equal({ "account_switched_off" => 2, "coach_has_no_rate" => 1, "coach_not_moved" => 1, "crosses_8am_singapore" => 1,
                   "deleted_in_v1" => 1, "first_booking_never_accepted" => 1, "latest_booking_off_pattern" => 1,
                   "next_time_in_the_past" => 1, "not_running_in_v1" => 2, "slots_not_back_to_back" => 1, "student_not_moved" => 1 },
                 weekly.skipped)
    assert_equal weekly.in_v1, weekly.written + weekly.skipped.values.sum
  end

  test "v2 works out a moved weekly lesson's next weeks at its usual Singapore time" do
    import

    lisa = series(:daniel_lisa)
    occurrence = Series::Occurrences.new(lisa).between(NOW, NOW + 14.days).first
    assert_equal Time.zone.parse("2027-03-02 10:00"), occurrence.usual_starts_at
    assert_equal Time.zone.parse("2027-03-02 12:00"), occurrence.ends_at
  end
end
