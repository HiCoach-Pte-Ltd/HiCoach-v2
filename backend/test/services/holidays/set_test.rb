require "test_helper"

module Holidays
  class SetTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def set(starts_on, ends_on, now: self.now)
      Set.new(coach, starts_on: Date.iso8601(starts_on), ends_on: Date.iso8601(ends_on), now: now).call
    end

    test "setting it skips the series weeks, cancels created lessons and tells each payer once" do
      Set.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 16), now: t("2026-12-13 20:00")).call
      assert_equal [ "cancelled", "coach_holiday" ], [ lessons(:ravi_nair_dec_14).reload.status, lessons(:ravi_nair_dec_14).cancellation.reason ]
      assert SeriesWeek.exists?(usual_starts_at: t("2026-12-14 19:00"), status: "skipped", reason: "holiday")
      assert_equal 1, coach.penalty_points.count
      assert_equal 1, Notification.where(user: users(:ravi_nair), kind: "coach_holiday").count
      assert_equal 0, Notification.where(user: users(:ravi_nair), kind: "week_skipped").count
    end

    test "a far-off holiday's series weeks are never created later" do
      Set.new(coach, starts_on: Date.new(2027, 2, 1), ends_on: Date.new(2027, 2, 7), now: now).call
      Series::Extend.new(recurring_series(:ravi_mondays), now: t("2027-01-20 03:17")).call
      refute Lesson.exists?(starts_at: t("2027-02-01 19:00"))
      assert SeriesWeek.exists?(usual_starts_at: t("2027-02-01 19:00"), status: "skipped", reason: "holiday", coach_holiday: CoachHoliday.find_by!(starts_on: "2027-02-01"))
      assert Lesson.exists?(starts_at: t("2027-02-08 19:00")), "the week after the holiday is still created"
    end

    test "test_short_notice_counts_from_set_time" do
      Set.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 14), now: t("2026-12-13 19:00")).call
      assert_equal 0, coach.penalty_points.count   # Ravi's 7:00 pm lesson is exactly 24 hours away
      assert_equal "cancelled", lessons(:ravi_nair_dec_14).reload.status
    end

    test "test_holiday_edges_in_singapore_time" do
      late = create_confirmed(learner: :marcus, starts_at: t("2026-12-16 23:30"), ends_at: t("2026-12-17 00:30"))
      after = create_confirmed(learner: :marcus, starts_at: t("2026-12-17 00:15"), ends_at: t("2026-12-17 01:15"))
      Set.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 16), now: now).call
      assert_equal [ "cancelled", "confirmed" ], [ late.reload.status, after.reload.status ]
    end

    test "a lesson that runs past midnight into the holiday's first day is inside it; one that ends as it starts is not" do
      across = create_confirmed(learner: :marcus, starts_at: t("2026-12-13 23:30"), ends_at: t("2026-12-14 00:30"))
      before = create_confirmed(learner: :alex, starts_at: t("2026-12-13 22:00"), ends_at: t("2026-12-14 00:00"))
      result = set("2026-12-14", "2026-12-14")
      assert_equal [ "cancelled", "coach_holiday", "confirmed" ], [ across.reload.status, across.cancellation.reason, before.reload.status ]
      assert_includes result[:lessons].map { _1.dig(:lesson, :starts_at) }, "2026-12-13T23:30:00+08:00"
      assert_equal 1, Notification.where(user: users(:marcus), kind: "coach_holiday").count
    end

    test "the done line uses full names for payers who share a first name" do
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-17 07:00"), ends_at: t("2026-12-17 08:00"))
      result = set("2026-12-17", "2026-12-17")
      assert_equal [ "Sarah Koh on Thu 17 Dec and Sarah Chen on Thu 17 Dec. Sarah Koh and Sarah Chen aren't charged." ], result[:done][:lines]
      assert_equal "Sarah Koh and Sarah Chen have been told", result[:done][:told]
    end

    test "a lesson that has started is not cancelled, one still to come today is" do
      started = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 08:00"), ends_at: t("2026-12-12 09:00"))
      set("2026-12-12", "2026-12-12")
      assert_equal [ "confirmed", "cancelled" ], [ started.reload.status, lessons(:chloe_today).reload.status ]
    end

    test "a lesson less than 24 hours away that is not in a series gets one point, a later one none" do
      soon = create_confirmed(learner: :marcus, starts_at: t("2026-12-13 07:00"), ends_at: t("2026-12-13 08:00"))
      later = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:00"))
      set("2026-12-13", "2026-12-14")
      assert_equal [ "holiday_within_24_hours" ], PenaltyPoint.where(lesson: [ soon, later ]).pluck(:reason)
      assert_equal [ soon.id ], PenaltyPoint.where(lesson: [ soon, later ]).pluck(:lesson_id)
      assert_equal [ "coach_holiday", CoachHoliday.find_by!(starts_on: "2026-12-13").id, coach.user.id ],
                   [ soon.cancellation.reason, soon.cancellation.coach_holiday_id, soon.cancellation.cancelled_by_id ]
    end

    test "a lesson link nobody has accepted gives no point, however near it is, and the review says none" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-13 07:00"), ends_at: t("2026-12-13 08:00"), status: "waiting_for_student")
      booked = create_confirmed(learner: :alex, starts_at: t("2026-12-13 08:30"), ends_at: t("2026-12-13 09:30"))
      entries = set("2026-12-13", "2026-12-13")[:lessons].index_by { _1.dig(:lesson, :id) }
      assert_equal [ "cancelled", "coach_holiday" ], [ link.reload.status, link.cancellation.reason ]
      assert_equal [ booked.id ], PenaltyPoint.where(lesson: [ link, booked ]).pluck(:lesson_id)
      assert_equal [ false, true ], [ link, booked ].map { entries[_1.id][:within_24_hours] }
      assert_no_match(/penalty/i, entries[link.id][:outcome].join(" "))
      assert_includes entries[booked.id][:outcome], "You get 1 penalty point."
    end

    test "a series lesson less than 24 hours away gets exactly one point" do
      set("2026-12-12", "2026-12-12")
      assert_equal 1, PenaltyPoint.where(lesson: lessons(:chloe_today)).count
      assert_equal 0, Notification.where(kind: "week_skipped").count
    end

    test "a lesson waiting for the student is cancelled, a reschedule waiting on a cancelled lesson lapses" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-15 07:00"), ends_at: t("2026-12-15 08:00"), status: "waiting_for_student")
      move_alex_into(t("2026-12-20 07:00"))   # beyond the holiday: the lesson's cancellation lapses it
      set("2026-12-13", "2026-12-15")
      assert_equal "cancelled", link.reload.status
      assert_equal "lapsed", reschedule_requests(:alex_moves_sunday).reload.status
    end

    test "waiting bookings in the dates are declined with no point, a waiting series request is left" do
      set("2026-12-14", "2026-12-16")
      assert_equal [ "declined", "declined" ], [ lessons(:james_wu_request).reload.status, lessons(:priya_request).reload.status ]
      assert_equal [ users(:james_wu).id, users(:priya).id ].sort, Notification.where(kind: "booking_declined").pluck(:user_id).sort
      assert_nil lessons(:james_wu_request).cancellation
      assert_equal "waiting_for_coach", recurring_series(:sarah_koh_wednesdays).reload.status
      assert_equal "waiting_for_coach", lessons(:mei_nina_request).reload.status, "another coach's request is not touched"
    end

    def move_alex_into(starts_at)
      reschedule_requests(:alex_moves_sunday).update!(new_starts_at: starts_at, new_ends_at: starts_at + 1.hour)
    end

    def coach_proposal(lesson, starts_at)
      RescheduleRequest.create!(lesson: lesson, requested_by: coach.user, new_starts_at: starts_at, new_ends_at: starts_at + 1.hour,
                                scope: "this_lesson", status: "waiting")
    end

    test "a student's request to move a lesson into the holiday is declined and the student told, the lesson stays" do
      move_alex_into(t("2026-12-15 07:00"))
      set("2026-12-14", "2026-12-16")
      request = reschedule_requests(:alex_moves_sunday).reload
      assert_equal [ "declined", coach.user.id ], [ request.status, request.answered_by_id ]
      assert_equal [ "confirmed", t("2026-12-13 10:00") ], [ lessons(:alex_next_sunday).reload.status, lessons(:alex_next_sunday).starts_at ]
      note = Notification.find_by!(user: users(:alex), kind: "reschedule_declined")
      assert_equal [ lessons(:alex_next_sunday), "2026-12-15T07:00:00+08:00" ], [ note.lesson, note.data["starts_at"] ]
    end

    test "a request on a lesson the holiday cancels is lapsed by the cancellation, not declined or named" do
      move_alex_into(t("2026-12-15 07:00"))
      result = set("2026-12-13", "2026-12-16")   # Alex's own Sun 13 Dec lesson is cancelled too
      assert_equal "cancelled", lessons(:alex_next_sunday).reload.status
      assert_equal "lapsed", reschedule_requests(:alex_moves_sunday).reload.status
      assert_equal 0, Notification.where(kind: "reschedule_declined").count
      assert_equal "2 requests in these dates are declined: James Wu and Priya Lim.", result.dig(:requests, :line)
    end

    test "a booking that overlaps the holiday from the day before is declined, one that ends as it starts is not" do
      across = create_request(learner: :marcus, starts_at: t("2026-12-13 23:00"), ends_at: t("2026-12-14 00:30"))
      before = create_request(learner: :alex, starts_at: t("2026-12-13 22:00"), ends_at: t("2026-12-14 00:00"))
      result = set("2026-12-14", "2026-12-14")
      assert_equal [ "declined", "waiting_for_coach" ], [ across.reload.status, before.reload.status ]
      assert_equal "1 request in these dates is declined: Marcus Tan.", result.dig(:requests, :line)
    end

    test "the coach's own proposal into the holiday lapses with no notification" do
      proposal = coach_proposal(lessons(:priya_next_sunday), t("2026-12-16 09:00"))
      assert_no_difference -> { Notification.where(user: users(:priya), kind: %w[reschedule_declined reschedule_withdrawn]).count } do
        set("2026-12-14", "2026-12-16")
      end
      assert_equal "lapsed", proposal.reload.status
      assert_equal "confirmed", lessons(:priya_next_sunday).reload.status
    end

    test "a request moving a lesson to a time outside the holiday, and a series change, are left waiting" do
      move_alex_into(t("2026-12-17 07:00"))
      change = RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:lisa), scope: "all_later",
                                         new_starts_at: t("2026-12-15 17:00"), new_ends_at: t("2026-12-15 18:00"), status: "waiting")
      set("2026-12-14", "2026-12-16")
      assert_equal [ "waiting", "waiting" ], [ reschedule_requests(:alex_moves_sunday).reload.status, change.reload.status ]
    end

    test "a parent is told whose lesson the holiday cancels" do
      set("2026-12-19", "2026-12-19")
      assert_equal "Daniel is away Sat 19 Dec. Chloe's lesson on Sat 19 Dec is cancelled. Nothing is charged. Chloe's lessons resume Sat 2 Jan.",
                   Notification.find_by!(user: users(:lisa), kind: "coach_holiday").body
    end

    test "each payer is told once, with the dates and when lessons resume" do
      set("2026-12-14", "2026-12-17")
      note = Notification.find_by!(user: users(:ravi_nair), kind: "coach_holiday")
      assert_equal CoachHoliday.find_by!(coach_profile: coach, starts_on: "2026-12-14"), note.coach_holiday
      assert_equal({ "starts_on" => "2026-12-14", "ends_on" => "2026-12-17", "resume_on" => "2026-12-21", "skipped_dates" => [ "2026-12-14" ],
                     "learners" => [ { "name" => "Ravi Nair", "cancelled" => [ "2026-12-14" ], "resume_on" => "2026-12-21" } ],
                     "coach_name" => "Daniel Reyes", "cancelled_lessons" => [ lessons(:ravi_nair_dec_14).id ] }, note.data)
      assert_equal "Daniel is away Mon 14 – Thu 17 Dec. Cancelled Mon 14 Dec. Nothing is charged. Lessons resume Mon 21 Dec.", note.body
      assert_equal 1, Notification.where(user: users(:sarah_chen), kind: "coach_holiday").count
      assert_equal 0, Notification.where(user: users(:lisa), kind: "coach_holiday").count
    end

    test "the done summary, Thu 24 - Sun 27 Dec" do
      coach_holidays(:daniel_christmas).destroy!
      SeriesWeek.delete_all
      give_credit(users(:lisa), 60)   # Chloe's lessons are paid with Lisa's credit
      RecurringSeries.where(status: "active").find_each { Series::Extend.new(_1, now: now).call }
      result = set("2026-12-24", "2026-12-27")
      assert_equal({ title: "2 lessons cancelled",
                     lines: [ "Sarah Chen on Thu 24 Dec and Chloe on Sat 26 Dec. Sarah isn't charged; Lisa has the credit back." ],
                     told: "Sarah Chen and Lisa Moh have been told",
                     resume: "Sarah Chen on Thu 31 Dec. Chloe on Sat 2 Jan.", long: nil }, result[:done])
      assert_equal [ "cancelled", "cancelled" ], Lesson.where(starts_at: [ t("2026-12-24 18:00"), t("2026-12-26 11:00") ]).pluck(:status)
      assert_equal [ users(:lisa).id, users(:sarah_chen).id ].sort, Notification.where(kind: "coach_holiday").pluck(:user_id).sort
    end

    test "a holiday with nothing to cancel still blocks the days" do
      result = set("2027-03-01", "2027-03-01")
      assert_equal "No lessons cancelled", result[:done][:title]
      assert CoachHoliday.exists?(starts_on: "2027-03-01", ends_on: "2027-03-01", set_at: now)
    end

    test "test_second_call_changes_nothing" do
      set("2027-01-11", "2027-01-12")
      assert_no_difference [ "CoachHoliday.count", "SeriesWeek.count", "Notification.count", "PenaltyPoint.count" ] do
        error = assert_raises(::Requests::Refused) { set("2027-01-12", "2027-01-13") }
        assert_equal "holiday_overlaps", error.code
      end
    end

    test "a bad range is refused and changes nothing" do
      assert_no_difference "CoachHoliday.count" do
        [ %w[2026-12-11 2026-12-14], %w[2026-12-16 2026-12-14] ].each do |from, to|
          assert_equal "invalid_date", assert_raises(::Requests::Refused) { set(from, to) }.code
        end
      end
    end

    test "another coach's holiday or lessons do not matter" do
      set("2026-12-14", "2026-12-18")   # Mei's holiday is the same days
      assert_equal "confirmed", lessons(:mei_nina_confirmed).reload.status
    end
  end
end
