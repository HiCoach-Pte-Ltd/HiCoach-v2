require "test_helper"

module Reschedules
  class AnswerTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def alex_request = reschedule_requests(:alex_moves_sunday)

    def answer(request, accept:, by: users(:daniel), at: now)
      Answer.new(request, by: by, accept: accept, now: at).call
    end

    def refusal(request, accept: true, by: users(:daniel), at: now)
      assert_raises(Requests::Refused) { answer(request, accept: accept, by: by, at: at) }
    end

    def chloe_request(requested_by: users(:lisa), **times)
      RescheduleRequest.create!({ lesson: lessons(:chloe_dec_19), requested_by: requested_by, scope: "this_lesson",
                                  new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"),
                                  created_at: t("2026-12-12 08:00") }.merge(times))
    end

    test "accepting Alex Tan's reschedule moves his lesson to Sun 13 Dec 7:00 am" do
      assert_equal lessons(:alex_next_sunday), answer(alex_request, accept: true)
      l = lessons(:alex_next_sunday).reload
      assert_equal [ t("2026-12-13 07:00"), t("2026-12-13 10:00"), 1 ], [ l.starts_at, l.original_starts_at, l.times_rescheduled ]
      assert_equal [ "accepted", now, users(:daniel) ], [ alex_request.reload.status, alex_request.answered_at, alex_request.answered_by ]
      assert Notification.exists?(user: users(:alex), kind: "reschedule_accepted", lesson: l)
    end

    test "declining Alex's reschedule leaves the lesson at 10:00 am" do
      answer(alex_request, accept: false)
      assert_equal t("2026-12-13 10:00"), lessons(:alex_next_sunday).reload.starts_at
      assert_equal [ "declined", now, users(:daniel) ], [ alex_request.reload.status, alex_request.answered_at, alex_request.answered_by ]
      n = Notification.find_by!(user: users(:alex), kind: "reschedule_declined")
      assert_equal "2026-12-13T07:00:00+08:00", n.data["starts_at"]
    end

    test "accepting declines other waiting requests for the new time" do
      other = create_request(learner: :marcus, starts_at: t("2026-12-13 07:00"), ends_at: t("2026-12-13 08:00"))
      answer(alex_request, accept: true)
      assert_equal [ "declined", "another_booking_accepted" ], [ other.reload.status, other.cancellation.reason ]
      assert Notification.exists?(user: users(:marcus), kind: "time_taken")
    end

    test "a confirmed lesson at the new time refuses the accept" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-13 06:30"), ends_at: t("2026-12-13 07:30"))
      assert_equal "time_taken", refusal(alex_request).code
      assert_equal "waiting", alex_request.reload.status
    end

    test "a move that overlaps the lesson's own time is not taken by itself" do
      alex_request.update!(new_starts_at: t("2026-12-13 10:30"), new_ends_at: t("2026-12-13 11:30"))
      answer(alex_request, accept: true)
      assert_equal t("2026-12-13 10:30"), lessons(:alex_next_sunday).reload.starts_at
    end

    test "a time a series holds refuses the accept" do
      alex_request.update!(new_starts_at: t("2027-01-18 19:00"), new_ends_at: t("2027-01-18 20:00"))
      assert_equal "held_by_series", refusal(alex_request).code
    end

    test "a new time in the coach's holiday refuses the accept" do
      lessons(:alex_next_sunday).update!(starts_at: t("2026-12-29 10:00"), ends_at: t("2026-12-29 11:00"))
      alex_request.update!(new_starts_at: t("2026-12-26 07:00"), new_ends_at: t("2026-12-26 08:00"))
      assert_equal "on_holiday", refusal(alex_request).code
    end

    test "Alex's request must be answered by 6:00 am Sun 13 Dec" do
      assert_equal t("2026-12-13 06:00"), alex_request.answer_by
      assert_equal "too_late", refusal(alex_request, at: t("2026-12-13 06:00")).code
      assert_equal "too_late", refusal(alex_request, accept: false, at: t("2026-12-13 06:00")).code
    end

    test "the deadline is never after the lesson's own start" do
      alex_request.update!(new_starts_at: t("2026-12-14 07:00"), new_ends_at: t("2026-12-14 08:00"))
      assert_equal t("2026-12-13 10:00"), alex_request.answer_by
    end

    test "a request made inside the hour before its new time can be answered until that time" do
      req = chloe_request(new_starts_at: t("2026-12-12 09:30"), new_ends_at: t("2026-12-12 10:30"), created_at: t("2026-12-12 08:40"))
      assert_equal t("2026-12-12 09:30"), req.answer_by
    end

    test "moving one series lesson records the moved week" do
      req = RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:lisa), scope: "this_lesson",
                                      new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"))
      Answer.new(req, by: users(:daniel), accept: true, now: now).call
      assert SeriesWeek.exists?(usual_starts_at: t("2026-12-19 11:00"), status: "moved", starts_at: t("2026-12-20 09:00"))
    end

    test "the moved week names its lesson and keeps the lesson's week" do
      answer(chloe_request, accept: true)
      week = SeriesWeek.find_by!(recurring_series: recurring_series(:chloe_saturdays), usual_starts_at: t("2026-12-19 11:00"))
      assert_equal [ "coach_choice", lessons(:chloe_dec_19), t("2026-12-20 10:00") ], [ week.reason, week.lesson, week.ends_at ]
      assert_equal t("2026-12-19 11:00"), lessons(:chloe_dec_19).reload.series_usual_starts_at
    end

    test "a week moved twice keeps one record, at the latest time" do
      answer(chloe_request, accept: true)
      second = chloe_request(new_starts_at: t("2026-12-20 15:00"), new_ends_at: t("2026-12-20 16:00"))
      answer(second, accept: true)
      weeks = SeriesWeek.where(recurring_series: recurring_series(:chloe_saturdays), usual_starts_at: t("2026-12-19 11:00"))
      assert_equal [ t("2026-12-20 15:00") ], weeks.map(&:starts_at)
    end

    test "the student answers the coach's proposal, and the coach is told" do
      req = chloe_request(requested_by: users(:daniel))
      answer(req, accept: true, by: users(:lisa))
      assert_equal [ "accepted", users(:lisa) ], [ req.reload.status, req.answered_by ]
      assert_equal t("2026-12-20 09:00"), lessons(:chloe_dec_19).reload.starts_at
      assert Notification.exists?(user: users(:daniel), kind: "reschedule_accepted")
    end

    test "only the other side answers" do
      assert_raises(ArgumentError) { answer(alex_request, accept: true, by: users(:alex)) }
      assert_raises(ArgumentError) { answer(chloe_request(requested_by: users(:daniel)), accept: true, by: users(:daniel)) }
    end

    test "a waiting request whose lesson is no longer open is refused" do
      lessons(:alex_next_sunday).update!(status: "cancelled")
      assert_equal "not_waiting", refusal(alex_request).code
      assert_equal "not_waiting", refusal(alex_request, accept: false).code
      assert_equal "waiting", alex_request.reload.status
    end

    test "a request on a lesson waiting for the student is not answered here" do
      lessons(:alex_next_sunday).update!(status: "waiting_for_student")
      assert_no_difference("Notification.count") { assert_equal "not_waiting", refusal(alex_request).code }
      assert_equal [ "waiting", t("2026-12-13 10:00") ], [ alex_request.reload.status, lessons(:alex_next_sunday).reload.starts_at ]
    end

    test "test_second_call_changes_nothing" do
      answer(alex_request, accept: true)
      assert_no_difference([ "Notification.count", "SeriesWeek.count" ]) do
        assert_equal "not_waiting", refusal(alex_request).code
        assert_equal "not_waiting", refusal(alex_request, accept: false).code
      end
      l = lessons(:alex_next_sunday).reload
      assert_equal [ t("2026-12-13 07:00"), 1, "accepted" ], [ l.starts_at, l.times_rescheduled, alex_request.reload.status ]
    end
  end
end
