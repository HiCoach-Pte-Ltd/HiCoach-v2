# The made-up weekly lessons of the made-up v1, with the bookings v1 made for their weeks. Nobody here is
# real. Loaded last, after the coaches and students these use. The tests that read them run on Monday
# 1 Mar 2027 (Import::V1::WeeklyLessonsTest::NOW).
#
# v1 keeps a weekly lesson's slots as "HH:MM" in UTC: 10:00am in Singapore is "02:00". Its next week
# (next_time) and first lesson (start_time) are UTC moments.
module V1Database
  add "coaches", [ { id: id("coach-marcus"), user_id: id(:inactive), hourly_rate: 70, created_at: Time.utc(2025, 6, 1), updated_at: Time.utc(2025, 6, 1) } ]
  add "students", [ { id: id("student-alex"), user_id: id(:switched_off), created_at: Time.utc(2025, 6, 1), updated_at: Time.utc(2025, 6, 1) } ]
  add "locations", [
    { id: id("location-lisa"), address: "Bishan Park, court 3", is_default: true, locationable_type: "Student", locationable_id: id("student-lisa"),
      created_at: Time.utc(2025, 6, 2), updated_at: Time.utc(2025, 6, 2) },
    { id: id("location-lisa_old"), address: "Toa Payoh Sports Centre", is_default: false, locationable_type: "Student",
      locationable_id: id("student-lisa"), created_at: Time.utc(2025, 6, 1), updated_at: Time.utc(2025, 6, 1) }
  ]
  add "platform_settings", [ { id: id("setting-late_policy"), key: "late_policy", value: "12", created_at: Time.utc(2025, 1, 1), updated_at: Time.utc(2025, 1, 1) } ]

  slot = ->(from, to) { { start_time: from, end_time: to } }
  weekly = lambda do |name, coach_name, student_name, first, slots, next_time, **more|
    { id: id("weekly-#{name}"), coach_id: id("coach-#{coach_name}"), student_id: id("student-#{student_name}"), status: "processing",
      interval: "weekly", start_time: first, next_time: next_time, recurrence_times: slots.to_json,
      created_at: first - 3.days, updated_at: first - 3.days }.merge(more)
  end
  # A week v1 booked: the booking, and the item that ties it to its weekly lesson.
  weeks = []
  items = []
  week = lambda do |name, weekly_name, starts_at, status, **more|
    weekly_row = ROWS["recurring_lessons"].find { _1[:id] == id("weekly-#{weekly_name}") }
    weeks << { id: id("booking-#{name}"), coach_id: weekly_row[:coach_id], student_id: weekly_row[:student_id], status: status, sub_total: 80,
               weekly_repeat: true, start_at: starts_at, created_at: starts_at - 2.days, updated_at: starts_at - 2.days }.merge(more)
    items << { id: id("item-#{name}"), status: "paid", booking_id: id("booking-#{name}"), recurring_lesson_id: weekly_row[:id],
               created_at: starts_at - 2.days, updated_at: starts_at - 2.days }
  end

  add "recurring_lessons", [
    # Moved: two hours from 10am on Tuesdays, at S$80, at Lisa's default address.
    weekly.call(:daniel_lisa, :daniel, :lisa, Time.utc(2027, 1, 5, 2), [ slot.("02:00", "03:00"), slot.("03:00", "04:00") ], Time.utc(2027, 3, 9, 2)),
    # Moved, waiting for the coach: 6:30pm on Thursdays, its first lesson not answered yet.
    weekly.call(:chloe_waiting, :daniel, :chloe_one, Time.utc(2027, 3, 4, 10, 30), [ slot.("10:30", "11:30") ], Time.utc(2027, 3, 11, 10, 30)),
    # Moved, though no week was booked since October (Joshua, 18 Dec 2026).
    weekly.call(:daniel_priya, :daniel, :priya, Time.utc(2026, 10, 3, 1), [ slot.("01:00", "02:00") ], Time.utc(2027, 3, 13, 1)),
    # Moved as a new request: its only booking was cancelled (Joshua, 22 Dec 2026).
    weekly.call(:declined, :daniel, :lisa, Time.utc(2027, 2, 26, 2), [ slot.("02:00", "03:00") ], Time.utc(2027, 3, 5, 2)),
    # Set aside for a person to check.
    weekly.call(:stopped, :daniel, :lisa, Time.utc(2026, 11, 2, 2), [ slot.("02:00", "03:00") ], Time.utc(2027, 2, 1, 2)),
    # 7am to 8am in Singapore is 23:00 to "00:00" in UTC.
    weekly.call(:early, :daniel, :lisa, Time.utc(2027, 1, 4, 23), [ slot.("23:00", "00:00") ], Time.utc(2027, 3, 1, 23)),
    weekly.call(:gap, :daniel, :lisa, Time.utc(2027, 1, 6, 2), [ slot.("02:00", "03:00"), slot.("04:00", "05:00") ], Time.utc(2027, 3, 3, 2)),
    weekly.call(:moved_day, :daniel, :lisa, Time.utc(2027, 1, 5, 6), [ slot.("06:00", "07:00") ], Time.utc(2027, 3, 2, 6)),
    weekly.call(:no_slots, :daniel, :lisa, Time.utc(2027, 1, 8, 2), nil, Time.utc(2027, 3, 5, 2)),
    weekly.call(:empty_slot, :daniel, :lisa, Time.utc(2027, 1, 8, 3), [ slot.(nil, "") ], Time.utc(2027, 3, 5, 3)),
    # Left out.
    weekly.call(:cancelled, :daniel, :lisa, Time.utc(2027, 1, 7, 2), [ slot.("02:00", "03:00") ], Time.utc(2027, 3, 4, 2), status: "cancelled"),
    weekly.call(:deleted, :daniel, :lisa, Time.utc(2027, 1, 7, 3), [ slot.("03:00", "04:00") ], Time.utc(2027, 3, 4, 3), deleted_at: Time.utc(2027, 2, 1)),
    weekly.call(:nora_lisa, :nora_one, :lisa, Time.utc(2027, 1, 7, 2), [ slot.("02:00", "03:00") ], Time.utc(2027, 3, 4, 2)),
    weekly.call(:daniel_seeded, :daniel, :seeded, Time.utc(2027, 1, 7, 2), [ slot.("02:00", "03:00") ], Time.utc(2027, 3, 4, 2)),
    weekly.call(:daniel_alex, :daniel, :alex, Time.utc(2027, 1, 7, 4), [ slot.("04:00", "05:00") ], Time.utc(2027, 3, 4, 4)),
    weekly.call(:marcus_lisa, :marcus, :lisa, Time.utc(2027, 1, 7, 2), [ slot.("02:00", "03:00") ], Time.utc(2027, 3, 4, 2)),
    weekly.call(:ben_lisa, :ben, :lisa, Time.utc(2027, 1, 7, 2), [ slot.("02:00", "03:00") ], Time.utc(2027, 3, 4, 2))
  ]

  week.call(:daniel_lisa_first, :daniel_lisa, Time.utc(2027, 1, 5, 2), "completed")
  # 15 minutes late, for the coach's travel time: still the usual week.
  week.call(:daniel_lisa_now, :daniel_lisa, Time.utc(2027, 3, 2, 2, 15), "upcoming", sub_total: 140)
  week.call(:chloe_waiting_first, :chloe_waiting, Time.utc(2027, 3, 4, 10, 30), "waiting_for_confirmation", sub_total: 0, payment_type: "credit")
  week.call(:daniel_priya_first, :daniel_priya, Time.utc(2026, 10, 3, 1), "completed")
  week.call(:declined_first, :declined, Time.utc(2027, 2, 26, 2), "cancelled")
  # A week v1 kept no start for.
  week.call(:daniel_priya_no_start, :daniel_priya, Time.utc(2026, 10, 10, 1), "completed", start_at: nil)
  # Usually Tuesday 2pm in Singapore; its latest week was on a Wednesday.
  week.call(:moved_day_first, :moved_day, Time.utc(2027, 1, 5, 6), "completed")
  week.call(:moved_day_latest, :moved_day, Time.utc(2027, 2, 24, 6), "upcoming")
  add "bookings", weeks
  add "recurring_lesson_items", items
end
