# The made-up upcoming bookings of the made-up v1: single lessons, the weeks of weekly lessons (whose rows are
# in weekly.rb) and the ones a person settles by hand. Nobody here is real. The tests that read them run on
# Monday 1 Mar 2027 at noon in Singapore (Import::V1::UpcomingLessonsTest::NOW).
module V1Database
  bookings = []
  items = []
  # A booking and its 1-hour slots, the last one shortened to make up minutes in all.
  booking = lambda do |name, coach_name, student_name, starts_at, minutes, status: "upcoming", sub_total: nil, item_type: "LessonSession", **more|
    bookings << { id: id("booking-#{name}"), coach_id: id("coach-#{coach_name}"), student_id: id("student-#{student_name}"), status: status,
                  sub_total: sub_total || minutes * 80 / 60, start_at: starts_at, created_at: starts_at - 3.days, updated_at: starts_at - 3.days }.merge(more)
    minutes.fdiv(60).ceil.times do |hour|
      items << { id: id("booking_item-#{name}-#{hour}"), booking_id: id("booking-#{name}"), bookable_type: item_type, bookable_id: id("slot-#{name}-#{hour}"),
                 price: 80, duration_minutes: [ minutes - hour * 60, 60 ].min, created_at: starts_at - 3.days, updated_at: starts_at - 3.days }
    end
  end

  # The slots of weeks booked in weekly.rb (loaded after this file). Lisa's Tuesday week starts 15 minutes late,
  # for the coach's travel time, and costs S$140 for 105 minutes; Chloe's first week is paid by credit.
  [ [ :daniel_lisa_now, 105, 140 ], [ :chloe_waiting_first, 60, 0 ] ].each do |name, minutes, price|
    items << { id: id("booking_item-#{name}"), booking_id: id("booking-#{name}"), bookable_type: "LessonSession", bookable_id: id("slot-#{name}"),
               price: price, duration_minutes: minutes, created_at: Time.utc(2027, 2, 20), updated_at: Time.utc(2027, 2, 20) }
  end

  # Lisa's single lesson: Wednesday 11am, at a court of its own.
  booking.call(:lisa_single, :daniel, :lisa, Time.utc(2027, 3, 3, 3), 60, sub_total: 80)
  add "locations", [ { id: id("location-lisa_single"), address: "Clementi Sports Hall, court 2", locationable_type: "Booking",
                       locationable_id: id("booking-lisa_single"), created_at: Time.utc(2027, 2, 28), updated_at: Time.utc(2027, 2, 28) } ]
  # Weekly bookings v1 kept no record of: next Tuesday's joins Lisa's weekly lesson; a second one in this
  # week's slot comes in as a single lesson.
  booking.call(:lisa_no_record, :daniel, :lisa, Time.utc(2027, 3, 9, 2), 120, weekly_repeat: true)
  booking.call(:lisa_second_this_week, :daniel, :lisa, Time.utc(2027, 3, 2, 2, 30), 60, weekly_repeat: true)
  # A week of Lisa's weekly lesson moved from Tuesday 16 Mar to Thursday 18 Mar.
  booking.call(:lisa_moved_week, :daniel, :lisa, Time.utc(2027, 3, 18, 3), 120)
  # The week after is at the usual time, so the weekly lesson isn't set aside (findings, section 4, step 2e).
  booking.call(:lisa_week_after, :daniel, :lisa, Time.utc(2027, 3, 23, 2), 120)
  add "recurring_lesson_items", [
    { id: id("item-lisa_moved_week"), status: "paid", booking_id: id("booking-lisa_moved_week"), recurring_lesson_id: id("weekly-daniel_lisa"),
      created_at: Time.utc(2027, 3, 12), updated_at: Time.utc(2027, 3, 12) },
    { id: id("item-lisa_week_after"), status: "paid", booking_id: id("booking-lisa_week_after"), recurring_lesson_id: id("weekly-daniel_lisa"),
      created_at: Time.utc(2027, 3, 20), updated_at: Time.utc(2027, 3, 20) }
  ]
  # Tom's credit lesson with Daniel, whose wallet is empty now: the credit it took comes over with it.
  booking.call(:tom_credit, :daniel, :tom, Time.utc(2027, 3, 5, 9), 60, sub_total: 0, payment_type: "credit")
  add "wallets", [ { id: id("wallet-daniel_tom"), coach_id: id("coach-daniel"), student_id: id("student-tom"), available_credits: 0,
                     total_credits: 1, expired_at: Time.utc(2030, 5, 31, 23, 59, 59), created_at: Time.utc(2025, 12, 1), updated_at: Time.utc(2025, 12, 3) } ]

  # Left out.
  # Priya's wallets with Daniel have expired or have no expiry date.
  booking.call(:priya_credit, :daniel, :priya, Time.utc(2027, 3, 5, 2), 60, sub_total: 0, payment_type: "credit")
  booking.call(:lisa_pending_cancel, :daniel, :lisa, Time.utc(2027, 3, 4, 2), 60, status: "cancellation_pending")
  booking.call(:lisa_hot_slot, :daniel, :lisa, Time.utc(2027, 3, 4, 4), 60, item_type: "HotSlot")
  booking.call(:lisa_weather, :daniel, :lisa, Time.utc(2027, 3, 4, 6), 60)
  add "cancellation_requests", [ { id: id("weather-lisa"), cancellable_type: "Booking", cancellable_id: id("booking-lisa_weather"), coach_id: id("coach-daniel"),
                                   student_id: id("student-lisa"), status: "pending", created_at: Time.utc(2027, 3, 1), updated_at: Time.utc(2027, 3, 1) } ]
  bookings << { id: id("booking-lisa_no_slots"), coach_id: id("coach-daniel"), student_id: id("student-lisa"), status: "upcoming", sub_total: 80,
                start_at: Time.utc(2027, 3, 4, 8), created_at: Time.utc(2027, 3, 1), updated_at: Time.utc(2027, 3, 1) }
  booking.call(:alex_upcoming, :daniel, :alex, Time.utc(2027, 3, 4, 9), 60)
  booking.call(:nora_lisa_upcoming, :nora_one, :lisa, Time.utc(2027, 3, 4, 9), 60)
  # Under way at noon, and v1 has taken Lisa's card for it (30 minutes after its start).
  booking.call(:lisa_under_way, :daniel, :lisa, Time.utc(2027, 3, 1, 3, 15), 60)
  add "payment_transactions", [ { id: id("charge-lisa_under_way"), amount: 8000, currency: "sgd", status: "succeeded", transaction_type: "captured",
                                  user_id: id(:lisa), coach_id: id("coach-daniel"), payable_type: "Booking", payable_id: id("booking-lisa_under_way"),
                                  created_at: Time.utc(2027, 3, 1, 3, 45), updated_at: Time.utc(2027, 3, 1, 3, 45) } ]
  # Not upcoming: ended this morning, so the past lessons (piece 8) take it.
  booking.call(:lisa_this_morning, :daniel, :lisa, Time.utc(2027, 3, 1, 1), 60)

  add "bookings", bookings
  add "booking_items", items
end
