require "test_helper"

module Requests
  class AcceptBookingTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def accept_booking(lesson, at: now)
      AcceptBooking.new(coach, lesson, now: at).call
    end

    def refusal(lesson, at: now)
      assert_raises(Requests::Refused) { accept_booking(lesson, at: at) }
    end

    test "accepting James Wu confirms him and declines Priya Lim's request for the same time" do
      r = accept_booking(lessons(:james_wu_request))
      assert_equal [ "confirmed", "declined" ], [ lessons(:james_wu_request).reload.status, lessons(:priya_request).reload.status ]
      assert_equal "another_booking_accepted", lessons(:priya_request).cancellation.reason
      assert_equal [ "Priya Lim" ], r.declined_names
      assert_equal lessons(:james_wu_request), r.lesson
      assert Notification.exists?(user: users(:priya), kind: "time_taken")
      assert_equal 2, Coach::Requests.waiting_count(coach)
    end

    test "accepting James Wu makes him one of Daniel's students, from the day he is accepted" do
      lesson = lessons(:james_wu_request)
      assert_not CoachStudent.exists?(coach_profile: coach, learner: lesson.learner)
      accept_booking(lesson)
      pair = CoachStudent.find_by!(coach_profile: coach, payer: lesson.payer, learner: lesson.learner)
      assert_equal Date.new(2026, 12, 12), pair.joined_on
      assert_includes Coach::StudentSearch.new(coach, query: "James", now: now).call[:students].map { _1[:name] }, "James Wu"
    end

    test "James Wu is told the lesson is confirmed" do
      accept_booking(lessons(:james_wu_request))
      assert Notification.exists?(user: users(:james_wu), kind: "booking_accepted", lesson: lessons(:james_wu_request))
    end

    test "test_touching_requests_do_not_compete" do
      other = create_request(learner: :marcus, starts_at: t("2026-12-15 19:00"), ends_at: t("2026-12-15 20:00"))
      accept_booking(lessons(:james_wu_request))
      assert_equal "waiting_for_coach", other.reload.status
    end

    test "a booking 8 weeks out at Sarah Koh's requested Wednesday time declines her whole series request" do
      create_request(learner: :marcus, starts_at: t("2027-02-03 19:00"), ends_at: t("2027-02-03 20:00")).then { accept_booking(_1) }
      assert_equal "declined", recurring_series(:sarah_koh_wednesdays).reload.status
    end

    test "a weekly request that loses one of its weeks closes with every lesson it had asked for" do
      first = create_request(learner: :sarah_koh, starts_at: t("2026-12-16 19:00"), ends_at: t("2026-12-16 20:00"),
                             recurring_series: recurring_series(:sarah_koh_wednesdays), series_usual_starts_at: t("2026-12-16 19:00"))
      create_request(learner: :marcus, starts_at: t("2027-02-03 19:00"), ends_at: t("2027-02-03 20:00")).then { accept_booking(_1) }
      assert_equal [ "declined", "another_booking_accepted" ], [ first.reload.status, first.cancellation.reason ]
    end

    test "a booking at a time Ravi Nair's series holds is refused, naming the series" do
      l = create_request(learner: :marcus, starts_at: t("2027-01-18 19:00"), ends_at: t("2027-01-18 20:00"))
      e = refusal(l)
      assert_equal "held_by_series", e.code
      assert_match "Ravi Nair's Monday series", e.message
      assert_equal "Ravi Nair's Monday series holds this time. Move or cancel that week's lesson first.", e.message
    end

    test "the refusals' wording" do
      assert_equal "The time to answer that request has passed.", refusal(lessons(:james_wu_request), at: t("2026-12-15 17:00")).message
      l = create_request(learner: :marcus, starts_at: t("2026-12-25 10:00"), ends_at: t("2026-12-25 11:00"))
      assert_equal "You're on holiday at that time.", refusal(l).message
      assert_equal "waiting_for_coach", l.reload.status
    end

    test "test_too_late_to_accept" do
      e = assert_raises(Requests::Refused) { AcceptBooking.new(coach, lessons(:james_wu_request), now: t("2026-12-15 17:00")).call }
      assert_equal "too_late", e.code
      assert_equal "waiting_for_coach", lessons(:james_wu_request).reload.status
    end

    test "a minute before the deadline is still in time" do
      accept_booking(lessons(:james_wu_request), at: t("2026-12-15 16:59"))
      assert_equal "confirmed", lessons(:james_wu_request).reload.status
    end

    test "a booking made inside the hour can be accepted until its start" do
      l = create_request(learner: :marcus, starts_at: t("2026-12-12 17:00"), ends_at: t("2026-12-12 18:00"), created_at: t("2026-12-12 16:30"))
      assert_equal t("2026-12-12 17:00"), l.answer_by
      accept_booking(l, at: t("2026-12-12 16:59"))
      assert_equal "confirmed", l.reload.status
    end

    test "a booking made exactly an hour ahead must be answered an hour ahead" do
      l = create_request(learner: :marcus, starts_at: t("2026-12-12 17:00"), ends_at: t("2026-12-12 18:00"), created_at: t("2026-12-12 16:00"))
      assert_equal t("2026-12-12 16:00"), l.answer_by
    end

    test "a confirmed lesson at that time refuses the accept" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-15 18:30"), ends_at: t("2026-12-15 19:30"))
      assert_equal "time_taken", refusal(lessons(:james_wu_request)).code
    end

    test "a lesson link waiting for the student does not refuse the accept: it closes and the student is told" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-15 18:30"), ends_at: t("2026-12-15 19:30"), status: "waiting_for_student")
      r = accept_booking(lessons(:james_wu_request))
      assert_equal "confirmed", lessons(:james_wu_request).reload.status
      assert_equal [ "cancelled", "another_booking_accepted" ], [ link.reload.status, link.cancellation.reason ]
      assert Notification.exists?(user: users(:marcus), kind: "time_taken", lesson: link)
      assert_equal [ "Priya Lim", "Marcus Tan" ].sort, r.declined_names.sort
    end

    test "a cancelled lesson at that time does not refuse the accept" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-15 18:00"), ends_at: t("2026-12-15 19:00"), status: "cancelled")
      accept_booking(lessons(:james_wu_request))
      assert_equal "confirmed", lessons(:james_wu_request).reload.status
    end

    test "a request inside the coach's holiday is refused" do
      l = create_request(learner: :marcus, starts_at: t("2026-12-27 23:30"), ends_at: t("2026-12-28 00:30"))
      assert_equal "on_holiday", refusal(l).code
    end

    test "a request starting just after the holiday is accepted" do
      l = create_request(learner: :marcus, starts_at: t("2026-12-28 00:15"), ends_at: t("2026-12-28 01:15"))
      accept_booking(l)
      assert_equal "confirmed", l.reload.status
    end

    test "a waiting request that belongs to a series request is not a booking to accept" do
      lessons(:priya_request).update!(recurring_series: recurring_series(:sarah_koh_wednesdays),
                                      series_usual_starts_at: lessons(:priya_request).starts_at)
      assert_equal "not_waiting", refusal(lessons(:priya_request)).code
    end

    test "test_second_call_changes_nothing" do
      accept_booking(lessons(:james_wu_request))
      assert_no_difference([ "Notification.count", "Cancellation.count" ]) do
        assert_equal "not_waiting", refusal(lessons(:james_wu_request)).code
      end
      assert_equal 1, Cancellation.where(reason: "another_booking_accepted").count
    end
  end
end
