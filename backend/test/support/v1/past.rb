# The made-up past bookings of the made-up v1: finished lessons, cancellations of each kind, and coaches'
# demerits. Nobody here is real. The tests that read them run on Monday 1 Mar 2027 at noon in Singapore
# (Import::V1::PastLessonsTest::NOW).
module V1Database
  bookings = []
  items = []
  slots = lambda do |name, minutes, at|
    items << { id: id("booking_item-#{name}"), booking_id: id("booking-#{name}"), bookable_type: "LessonSession", bookable_id: id("slot-#{name}"),
               price: 80, duration_minutes: minutes, created_at: at, updated_at: at }
  end
  booking = lambda do |name, coach_name, student_name, starts_at, status, minutes: 60, **more|
    bookings << { id: id("booking-#{name}"), coach_id: id("coach-#{coach_name}"), student_id: id("student-#{student_name}"), status: status,
                  sub_total: minutes * 80 / 60, start_at: starts_at, created_at: starts_at - 3.days, updated_at: starts_at - 3.days }.merge(more)
    slots.call(name, minutes, starts_at - 3.days) if minutes.positive?
  end
  # The slots of three past weeks booked in weekly.rb, the last one cancelled.
  slots.call(:daniel_lisa_first, 120, Time.utc(2027, 1, 3))
  slots.call(:daniel_priya_first, 60, Time.utc(2026, 10, 1))
  slots.call(:declined_first, 60, Time.utc(2027, 2, 24))

  add "cancellation_reasons", [
    { id: id("reason-standard"), name: "Change of plans", reason_type: "standard", created_at: Time.utc(2025, 1, 1), updated_at: Time.utc(2025, 1, 1) },
    { id: id("reason-card"), name: "Payment failed", reason_type: "failed_card", created_at: Time.utc(2025, 1, 1), updated_at: Time.utc(2025, 1, 1) }
  ]
  cancelled = ->(by, at, reason = "standard") { { cancelled_user_id: (id(by) if by), cancelled_at: at, cancellation_reason_id: (id("reason-#{reason}") if reason) } }

  # v1's record of a charge: one that went through, unless told otherwise.
  charges = []
  charge = lambda do |name, type: "captured", status: "succeeded"|
    charges << { id: id("charge-#{name}-#{type}"), amount: 8000, currency: "sgd", status: status, transaction_type: type, user_id: id(:lisa),
                 coach_id: id("coach-daniel"), payable_type: "Booking", payable_id: id("booking-#{name}"), created_at: Time.utc(2027, 2, 10),
                 updated_at: Time.utc(2027, 2, 10) }
  end
  # Paid for: the finished lesson and the late cancellation. The early cancellation was only ever held.
  charge.call(:lisa_finished)
  charge.call(:lisa_cancelled_late)
  charge.call(:coach_cancelled_early, type: "authorised", status: "requires_capture")
  charge.call(:lisa_refund_waiting)
  charge.call(:finished_charge_failed, status: "failed")

  # A finished lesson, at a court of its own. v1 still owed a refund on the next one.
  booking.call(:lisa_finished, :daniel, :lisa, Time.utc(2027, 2, 10, 3), "completed")
  add "locations", [ { id: id("location-lisa_finished"), address: "Kallang Tennis Hub, court 5", locationable_type: "Booking",
                       locationable_id: id("booking-lisa_finished"), created_at: Time.utc(2027, 2, 7), updated_at: Time.utc(2027, 2, 7) } ]
  booking.call(:lisa_refund_waiting, :daniel, :lisa, Time.utc(2027, 2, 11, 3), "completed", wait_refund: true)
  # Two more finished lessons: one booked with package credit, one whose charge failed.
  booking.call(:finished_by_credit, :daniel, :lisa, Time.utc(2027, 2, 8, 3), "completed", payment_type: "credit")
  booking.call(:finished_charge_failed, :daniel, :lisa, Time.utc(2027, 2, 9, 3), "completed")
  # Lisa cancelled 3 hours before (late, v1's window being 12 hours); Daniel cancelled 5 days before.
  booking.call(:lisa_cancelled_late, :daniel, :lisa, Time.utc(2027, 2, 12, 3), "cancelled", **cancelled.(:lisa, Time.utc(2027, 2, 12, 0)))
  booking.call(:coach_cancelled_early, :daniel, :lisa, Time.utc(2027, 2, 15, 3), "cancelled", **cancelled.(:daniel, Time.utc(2027, 2, 10, 3)))
  # Lisa's other ones, by what v1 recorded: no charge, though v1 flagged one, or a charge that failed; and
  # booked with credit, what its refund text says.
  late = Time.utc(2027, 2, 14, 0)
  booking.call(:late_not_charged, :daniel, :lisa, Time.utc(2027, 2, 14, 1), "cancelled", refund_amount: "$80.0", is_full_capture: true, **cancelled.(:lisa, late))
  booking.call(:late_charge_failed, :daniel, :lisa, Time.utc(2027, 2, 14, 2), "cancelled", **cancelled.(:lisa, late))
  charge.call(:late_charge_failed, status: "failed")
  by_credit = ->(name, hour, text, at = late, **more) { booking.call(name, :daniel, :lisa, Time.utc(2027, 2, 14, hour), "cancelled", payment_type: "credit", refund_amount: text, **cancelled.(:lisa, at), **more) }
  by_credit.call(:late_no_credits, 3, "No Credits")
  by_credit.call(:late_given_back, 4, "1 hour and 30 minutes")
  by_credit.call(:late_no_text, 5, nil)
  by_credit.call(:late_other_text, 6, "No Charge")
  by_credit.call(:early_no_credits, 7, "No Credits", Time.utc(2027, 2, 12))
  by_credit.call(:rain_no_credits, 8, "No Credits", due_to_weather: true)
  by_credit.call(:rain_given_back, 9, "1 hour", due_to_weather: true)
  # Daniel cancelled 7 hours before: late, and v1 gave him a demerit (twice, by a fault).
  booking.call(:coach_cancelled_late, :daniel, :lisa, Time.utc(2027, 2, 25, 3), "cancelled", **cancelled.(:daniel, Time.utc(2027, 2, 24, 20)))
  # A request Daniel never answered: v1's job cancels it in his name, with no reason.
  booking.call(:never_answered, :daniel, :lisa, Time.utc(2027, 2, 20, 3), "cancelled", **cancelled.(:daniel, Time.utc(2027, 2, 18, 3), nil))
  booking.call(:rained_off, :daniel, :lisa, Time.utc(2027, 2, 21, 3), "cancelled", due_to_weather: true, **cancelled.(:lisa, Time.utc(2027, 2, 21, 1)))
  booking.call(:card_failed, :daniel, :lisa, Time.utc(2027, 2, 22, 3), "cancelled", **cancelled.(nil, Time.utc(2027, 2, 21, 4), "card"))
  # A week of Priya's weekly lesson, cancelled and still to come: v2 must not book that Saturday again.
  booking.call(:priya_cancelled_week, :daniel, :priya, Time.utc(2027, 3, 13, 1), "cancelled", **cancelled.(:in_v2_already, Time.utc(2027, 2, 28)))
  add "recurring_lesson_items", [ { id: id("item-priya_cancelled_week"), status: "cancelled", booking_id: id("booking-priya_cancelled_week"),
                                    recurring_lesson_id: id("weekly-daniel_priya"), created_at: Time.utc(2027, 3, 10), updated_at: Time.utc(2027, 3, 10) } ]

  # Left out.
  add "students", [ { id: id("student-closed"), user_id: id(:closed), created_at: Time.utc(2025, 6, 1), updated_at: Time.utc(2025, 6, 1) } ]
  booking.call(:closed_student, :daniel, :closed, Time.utc(2026, 1, 5, 3), "completed")
  booking.call(:refunded, :daniel, :lisa, Time.utc(2027, 2, 1, 3), "refunded")
  booking.call(:no_start, :daniel, :lisa, Time.utc(2027, 2, 2, 3), "cancelled", start_at: nil)
  booking.call(:nora_finished, :nora_one, :lisa, Time.utc(2027, 2, 3, 3), "completed")

  demerit = lambda do |name, owner, at, reason: "late_cancellation", booking_name: "coach_cancelled_late", owner_type: "Coach"|
    { id: id("demerit-#{name}"), reason: reason, points: 1, owner_type: owner_type, owner_id: owner, resourceable_type: "Booking",
      resourceable_id: id("booking-#{booking_name}"), created_at: at, updated_at: at }
  end
  add "demerits", [
    # Daniel: one in December that reset long ago; one on 15 Feb and two for the late cancellation on 24 Feb, all still counted.
    demerit.call(:daniel_old, id("coach-daniel"), Time.utc(2026, 12, 1), booking_name: "gone"),
    demerit.call(:daniel_by_staff, id("coach-daniel"), Time.utc(2027, 2, 15), reason: "other", booking_name: "gone"),
    demerit.call(:daniel_late, id("coach-daniel"), Time.utc(2027, 2, 24, 20)),
    demerit.call(:daniel_late_again, id("coach-daniel"), Time.utc(2027, 2, 24, 20, 1)),
    # By staff, tied to a lesson that moves.
    demerit.call(:daniel_by_staff_for_lesson, id("coach-daniel"), Time.utc(2027, 2, 16), reason: "other", booking_name: "daniel_lisa_first"),
    # Maya's is more than 14 days old.
    demerit.call(:maya_old, id("coach-maya"), Time.utc(2027, 1, 1), booking_name: "gone"),
    demerit.call(:nora, id("coach-nora_one"), Time.utc(2027, 2, 25), booking_name: "gone"),
    demerit.call(:student, id("student-lisa"), Time.utc(2027, 2, 25), booking_name: "gone", owner_type: "Student")
  ]

  add "bookings", bookings
  add "payment_transactions", charges
  add "booking_items", items
end
