require "test_helper"
require "support/v1_database"

# Given the made-up v1 coaches (test/support/v1/teaching.rb), what v2 holds after the import.
class Import::V1::CoachesTest < ActiveSupport::TestCase
  include V1Database::Connected

  def import(**options) = Import::V1::Run.call(write: true, **options)

  def profile(name) = moved(name).coach_profile

  def hours(name) = profile(name).weekly_availabilities.order(:weekday, :start_minute).map { [ _1.weekday, _1.start_minute, _1.end_minute ] }

  def where(v1_table, name) = V1Import.find_by!(v1_table: v1_table, v1_id: V1Database.id(name))

  test "a coach gets a profile, Tennis at their rate and the coach role, and keeps the bio and the day it was made" do
    import

    daniel = profile(:daniel)
    assert_equal "Tennis coach in Bishan.", daniel.bio.lines(chomp: true).first # what follows it: about_coaches_test.rb
    assert_equal Time.utc(2025, 6, 1), daniel.created_at
    assert_equal [ [ "Tennis", 8000 ] ], daniel.coach_sports.map { [ _1.sport.name, _1.hourly_rate_cents ] }
    assert_includes moved(:daniel).roles, "coach"
    assert_equal Sport.where("lower(name) = 'tennis'").count, 1
  end

  test "v2 makes the web address by its own rule, past an address v2 already has" do
    import

    assert_equal "daniel-reyes-2", profile(:daniel).slug
    assert_equal "maya-goh", profile(:maya).slug
    assert_equal "ben-ong-2", profile(:ben).slug
  end

  test "verified carries over, dated from the last change to the coach row, as v1 keeps no day for it" do
    import

    assert_equal Time.utc(2025, 9, 1, 3), profile(:daniel).verified_at
    assert_nil profile(:maya).verified_at
  end

  test "a coach v1 hid from its search stays out of Find a coach, and the others are in it" do
    report = import

    assert_not profile(:ben).in_find_a_coach
    assert profile(:daniel).in_find_a_coach
    assert_equal 1, report.tables["coaches"].notes["stays_out_of_find_a_coach"]
  end

  test "with no such column in v1 the coaches are imported in Find a coach, and counted" do
    report = import(steps: [ Import::V1::People.new, Import::V1::Coaches.new(hidden: "not_in_search") ])

    assert profile(:ben).in_find_a_coach
    assert_equal 5, report.tables["coaches"].notes["hidden_from_search_v1_columns_not_as_expected"]
    assert_nil report.tables["coaches"].notes["stays_out_of_find_a_coach"]
  end

  test "a rate in cents stays exact, and no rate or a zero rate leaves Tennis without one" do
    import

    assert_equal 6550, profile(:maya).coach_sports.sole.hourly_rate_cents
    assert_nil profile(:ben).coach_sports.sole.hourly_rate_cents
    assert_nil profile(:in_v2_already).coach_sports.sole.hourly_rate_cents
    assert_nil profile(:ben).bio
  end

  test "a login v2 already had gets its coach profile, and keeps the roles it had" do
    priya = users(:priya)
    roles = priya.roles
    import

    assert_equal priya, moved(:in_v2_already)
    assert profile(:in_v2_already)
    assert_equal (roles + [ "coach" ]).uniq.sort, priya.reload.roles.sort
  end

  test "a login that already has a coach profile made in v2 keeps it, and the v1 coach row is left out" do
    made_in_v2 = CoachProfile.create!(user: users(:priya), bio: "Made in v2")
    report = import

    assert_equal made_in_v2, profile(:in_v2_already)
    assert_equal "Made in v2", made_in_v2.reload.bio
    assert_equal "profile_already_in_v2", where("coaches", "coach-priya").skip_reason
    assert_equal 1, report.tables["coaches"].skipped["profile_already_in_v2"]
  end

  test "deleted coaches, coaches whose login was left out and a login with two live coach rows are left out" do
    report = import

    assert_equal "deleted_in_v1", where("coaches", "coach-tom_deleted").skip_reason
    assert_equal "login_not_moved", where("coaches", "coach-seeded").skip_reason
    assert_equal %w[two_coach_rows_in_v1 two_coach_rows_in_v1], %w[coach-nora_one coach-nora_two].map { where("coaches", _1).skip_reason }
    assert_nil moved(:nora).coach_profile
    assert_not_includes moved(:nora).roles, "coach"
    assert_equal "coach_not_moved", where("schedules", "schedule-nora").skip_reason
    assert_equal "schedule_left_out", where("weekly_availabilities", "hours-nora_weekly").skip_reason
    assert_equal "schedule_left_out", where("specific_date_availabilities", "date-nora_blocked").skip_reason
    assert_equal({ "deleted_in_v1" => 1, "login_not_moved" => 1, "two_coach_rows_in_v1" => 2 }, report.tables["coaches"].skipped)
  end

  test "weekly hours come out in Singapore time on the weekday v1 names, with touching pieces joined" do
    import

    # Monday 7 to 9am, kept in v1 as Sunday 23:00 and Monday 00:00 UTC; Tuesday 6 to 7pm; Saturday 11pm to midnight.
    assert_equal [ [ 1, 420, 540 ], [ 2, 1080, 1140 ], [ 6, 1380, 1440 ] ], hours(:daniel)
    assert_equal profile(:daniel).id, where("weekly_availabilities", "hours-mon_8").v2_id
  end

  test "hours that run past midnight in Singapore or name no weekday are left out" do
    report = import

    assert_equal "crosses_midnight_in_singapore", where("weekly_availabilities", "hours-fri_late").skip_reason
    assert_equal "weekday_not_known", where("weekly_availabilities", "hours-no_day").skip_reason
    assert_equal "not_used_weekly_hours", where("daily_availabilities", "hours-daniel_daily").skip_reason
    assert_equal({ "crosses_midnight_in_singapore" => 1, "not_used_same_time_every_day" => 1, "schedule_left_out" => 2,
                   "weekday_not_known" => 1 }, report.tables["weekly_availabilities"].skipped)
  end

  test "the same time every day becomes the same block on all seven days, and the weekly rows are not used" do
    import

    assert_equal (1..7).map { [ _1, 540, 660 ] }, hours(:maya)
    assert_equal "not_used_same_time_every_day", where("weekly_availabilities", "hours-maya_weekly").skip_reason
    assert_equal profile(:maya).id, where("daily_availabilities", "hours-maya_9").v2_id
  end

  test "a coach with two schedules gets a profile with no hours, as which one v1 used can't be told" do
    import

    assert_equal [], hours(:ben)
    assert_equal %w[two_schedules_in_v1 two_schedules_in_v1], %w[schedule-ben_one schedule-ben_two].map { where("schedules", _1).skip_reason }
  end

  test "v1's gap between lessons becomes travel time" do
    import

    assert_equal 15, profile(:daniel).travel_minutes
    assert_equal 0, profile(:maya).travel_minutes
  end

  test "a gap that is not one of v2's choices takes the next one up, so the coach can still save their profile" do
    report = import

    priya = moved(:in_v2_already).coach_profile
    assert_equal 10, priya.travel_minutes
    assert priya.valid?, priya.errors.full_messages.to_sentence
    assert_equal 1, report.tables["schedules"].notes["gap_not_a_v2_choice"]
  end

  test "blocked dates become holidays, neighbouring days joined, each on the Singapore day v1 showed" do
    import

    holidays = profile(:daniel).coach_holidays.order(:starts_on).map { [ _1.starts_on, _1.ends_on ] }
    assert_equal [ [ Date.new(2027, 1, 4), Date.new(2027, 1, 5) ], [ Date.new(2027, 1, 10), Date.new(2027, 1, 10) ],
                   [ Date.new(2027, 1, 19), Date.new(2027, 1, 19) ] ], holidays
    assert_equal Time.utc(2025, 5, 1), profile(:daniel).coach_holidays.order(:starts_on).first.set_at
    assert_equal where("specific_date_availabilities", "date-jan_4").v2_id, where("specific_date_availabilities", "date-jan_5").v2_id
  end

  # Daniel's usual Monday is 7 to 9 am.
  test "a date with other hours than usual keeps them, and students are offered those alone" do
    report = import

    daniel = profile(:daniel)
    assert_equal [ [ Date.new(2027, 2, 1), 9 * 60, 10 * 60 ], [ Date.new(2027, 3, 8), 9 * 60, 11 * 60 ], [ Date.new(2027, 3, 15), 7 * 60, 9 * 60 ] ],
                 daniel.single_date_hours.order(:on).pluck(:on, :start_minute, :end_minute)
    offered = ->(day) { Coach::FreeSlots.new(daniel, date: Date.new(2027, 2, day), length_minutes: 60, now: t("2027-01-30 08:00")).starts_to_book.map { _1.first.strftime("%H:%M") } }
    assert_equal [ [ "09:00" ], %w[07:00 07:30 08:00] ], [ offered.(1), offered.(8) ]

    assert_equal daniel.id, where("specific_date_availabilities", "date-special").v2_id
    assert_equal daniel.id, where("specific_date_availability_slots", "slot-special").v2_id
    assert_equal 3, report.tables["specific_date_availabilities"].notes["other_hours_on_one_date"]
    assert_equal 5, report.tables["specific_date_availability_slots"].written
  end

  test "other hours that can't be told for sure are left for a person: none given, past midnight, no date, or no coach" do
    report = import

    %w[date-special_unknown date-special_late date-special_no_date].each do |row|
      assert_equal "special_hours_to_settle_by_hand", where("specific_date_availabilities", row).skip_reason
    end
    assert_equal "schedule_left_out", where("specific_date_availabilities", "date-special_nora").skip_reason
    assert_equal({ "special_hours_to_settle_by_hand" => 2 }, report.tables["specific_date_availability_slots"].skipped)
  end

  test "an imported coach's hours and booking page read as any coach's" do
    import

    daniel = profile(:daniel)
    assert daniel.valid?, daniel.errors.full_messages.to_sentence
    assert_equal "Mon", Coach::WeeklyHours.new(daniel).call[:days].first[:name]
    assert_equal [ { starts: "07:00", ends: "09:00", label: "7:00 am – 9:00 am" } ], Coach::WeeklyHours.new(daniel).call[:days].first[:blocks]
  end

  test "the report counts every coach table, and no row of a coach is unaccounted for" do
    report = import

    assert_empty %w[coaches daily_availabilities schedules specific_date_availabilities specific_date_availability_slots weekly_availabilities] -
                 report.tables.keys
    assert_equal 9, report.tables["coaches"].in_v1
    assert_equal 5, report.tables["coaches"].written
    assert_equal({ "no_rate" => 2, "rate_had_cents" => 1, "stays_out_of_find_a_coach" => 1, "verified_dated_from_last_change" => 1 }, report.tables["coaches"].notes)
    assert_not_includes report.to_s, "Bishan"
  end
end
