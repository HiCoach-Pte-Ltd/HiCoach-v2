# The made-up coaches of the made-up v1: coach rows, schedules, weekly and daily hours and blocked dates.
# Nobody here is real. Each row is one case the import's piece 3 must handle. Loaded after people.rb, whose
# users these rows point at.
#
# v1 keeps hours as UTC moments, sent by the phone after turning the coach's Singapore time into UTC, in
# 1-hour pieces; the date part is never read. sg(7) is 7:00am in Singapore, which v1 holds as 23:00 UTC.
module V1Database
  stamps = { created_at: Time.utc(2025, 6, 1), updated_at: Time.utc(2025, 6, 1) }
  sg = ->(hour) { Time.utc(2025, 6, 2) + (hour - 8).hours }
  coach = lambda do |name, person, **more|
    { id: id("coach-#{name}"), user_id: id(person), created_at: Time.utc(2025, 6, 1), updated_at: Time.utc(2025, 9, 1, 3) }.merge(more)
  end

  add "coaches", [
    # Written: verified, a rate in whole dollars, and the v2 address daniel-reyes is taken by v2's own Daniel.
    coach.call(:daniel, :daniel, bio: "Tennis coach in Bishan.", hourly_rate: 80, verified: true),
    # Written: an admin who also coaches, with a rate in cents.
    coach.call(:maya, :maya, bio: "", hourly_rate: 65.5),
    # Written onto a login v2 already had.
    coach.call(:priya, :in_v2_already, hourly_rate: 0),
    # Written with no rate, and hidden from v1's search.
    coach.call(:ben, :ben, hidden_from_search: true),
    # Left out: deleted, a login piece 1 left out, and two live rows for one login.
    coach.call(:tom_deleted, :tom, hourly_rate: 70, deleted_at: Time.utc(2025, 8, 1)),
    coach.call(:seeded, :seeded, hourly_rate: 50),
    coach.call(:nora_one, :nora, hourly_rate: 60),
    coach.call(:nora_two, :nora, hourly_rate: 90)
  ]

  schedule = ->(name, coach_name, **more) { { id: id("schedule-#{name}"), coach_id: id("coach-#{coach_name}") }.merge(stamps).merge(more) }
  add "schedules", [
    schedule.call(:daniel, :daniel, buffer_time_minutes: 15, weekdays: "{monday,tuesday,friday,saturday}"),
    schedule.call(:maya, :maya, same_time_everyday: true, buffer_time_minutes: nil),
    # 7 minutes is not one of v2's choices of travel time.
    schedule.call(:priya, :priya, buffer_time_minutes: 7),
    # Ben has two: which one v1 used can't be told.
    schedule.call(:ben_one, :ben), schedule.call(:ben_two, :ben),
    schedule.call(:nora, :nora_one)
  ]

  hours = ->(name, schedule_name, from, to, **more) { { id: id("hours-#{name}"), schedule_id: id("schedule-#{schedule_name}"), start_time: sg.(from), end_time: sg.(to) }.merge(stamps).merge(more) }
  add "weekly_availabilities", [
    # Monday 7 to 9am in Singapore, kept as two pieces that start on Sunday in UTC: one block, Monday 7 to 9am.
    hours.call(:mon_7, :daniel, 7, 8, weekday: "monday"),
    hours.call(:mon_8, :daniel, 8, 9, weekday: "monday"),
    hours.call(:tue_6pm, :daniel, 18, 19, weekday: "Tuesday"),
    # Saturday 11pm to midnight.
    hours.call(:sat_11pm, :daniel, 23, 24, weekday: "saturday"),
    # Friday 11pm to 1am runs past midnight in Singapore: left out.
    hours.call(:fri_late, :daniel, 23, 25, weekday: "friday"),
    hours.call(:no_day, :daniel, 10, 11, weekday: "funday"),
    # Maya has the same hours every day, so her weekly rows aren't used.
    hours.call(:maya_weekly, :maya, 15, 16, weekday: "monday"),
    hours.call(:ben_weekly, :ben_one, 9, 10, weekday: "monday"),
    hours.call(:nora_weekly, :nora, 9, 10, weekday: "monday")
  ]
  add "daily_availabilities", [
    hours.call(:maya_9, :maya, 9, 10),
    hours.call(:maya_10, :maya, 10, 11),
    # Daniel's schedule isn't "same time every day", so this isn't used.
    hours.call(:daniel_daily, :daniel, 12, 13)
  ]

  date = ->(name, schedule_name, day, **more) { { id: id("date-#{name}"), schedule_id: id("schedule-#{schedule_name}"), date: day, unavailable: true }.merge(stamps).merge(more) }
  add "specific_date_availabilities", [
    # Two neighbouring days: one holiday.
    date.call(:jan_4, :daniel, Date.new(2027, 1, 4)),
    date.call(:jan_5, :daniel, Date.new(2027, 1, 5), created_at: Time.utc(2025, 5, 1)),
    date.call(:jan_10, :daniel, Date.new(2027, 1, 10), time_zone: "Asia/Singapore"),
    # Midnight on 20 Jan at +13:00 is still 19 Jan in Singapore, the day v1 showed.
    date.call(:jan_20_far_east, :daniel, Date.new(2027, 1, 20), time_zone: "+13:00"),
    # Special hours on one date: v2 has no place for them.
    date.call(:special, :daniel, Date.new(2027, 2, 1), unavailable: false),
    # The same, later: a Monday with 9 to 11am in two pieces; a Tuesday v1 doesn't say is blocked or not, with no hours;
    # a Monday with his usual hours; a Wednesday late at night; no date; and a coach who isn't moved.
    date.call(:special_mar_8, :daniel, Date.new(2027, 3, 8), unavailable: false),
    date.call(:special_unknown, :daniel, Date.new(2027, 3, 9), unavailable: nil),
    date.call(:special_as_usual, :daniel, Date.new(2027, 3, 15), unavailable: false),
    date.call(:special_late, :daniel, Date.new(2027, 3, 17), unavailable: false),
    date.call(:special_no_date, :daniel, nil, unavailable: false),
    date.call(:special_nora, :nora, Date.new(2027, 3, 8), unavailable: false),
    date.call(:nora_blocked, :nora, Date.new(2027, 1, 4))
  ]
  add "specific_date_availability_slots", [
    { id: id("slot-special"), specific_date_availability_id: id("date-special"), start_time: sg.(9), end_time: sg.(10) },
    { id: id("slot-mar_8_9"), specific_date_availability_id: id("date-special_mar_8"), start_time: sg.(9), end_time: sg.(10) },
    { id: id("slot-mar_8_10"), specific_date_availability_id: id("date-special_mar_8"), start_time: sg.(10), end_time: sg.(11) },
    { id: id("slot-as_usual_7"), specific_date_availability_id: id("date-special_as_usual"), start_time: sg.(7), end_time: sg.(8) },
    { id: id("slot-as_usual_8"), specific_date_availability_id: id("date-special_as_usual"), start_time: sg.(8), end_time: sg.(9) },
    { id: id("slot-late"), specific_date_availability_id: id("date-special_late"), start_time: sg.(23), end_time: sg.(25) },
    { id: id("slot-nora"), specific_date_availability_id: id("date-special_nora"), start_time: sg.(9), end_time: sg.(10) }
  ].map { _1.merge(stamps) }
end
