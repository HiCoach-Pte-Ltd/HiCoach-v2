require "test_helper"

module Requests
  class DeclineBookingTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def decline(lesson, at: now)
      DeclineBooking.new(coach, lesson, now: at).call
    end

    test "declining James Wu leaves Priya Lim's request waiting" do
      assert_equal lessons(:james_wu_request), decline(lessons(:james_wu_request))
      assert_equal [ "declined", "waiting_for_coach" ], [ lessons(:james_wu_request).reload.status, lessons(:priya_request).reload.status ]
      assert_nil lessons(:james_wu_request).cancellation
      assert_equal 0, PenaltyPoint.count
    end

    test "James Wu is told, with the time he wanted" do
      decline(lessons(:james_wu_request))
      n = Notification.find_by!(user: users(:james_wu), kind: "booking_declined")
      assert_equal [ lessons(:james_wu_request), "2026-12-15T18:00:00+08:00", "2026-12-15T19:00:00+08:00" ],
                   [ n.lesson, n.data["starts_at"], n.data["ends_at"] ]
    end

    test "too late to decline at the deadline" do
      e = assert_raises(Requests::Refused) { decline(lessons(:james_wu_request), at: t("2026-12-15 17:00")) }
      assert_equal "too_late", e.code
    end

    test "test_second_call_changes_nothing" do
      decline(lessons(:james_wu_request))
      assert_no_difference("Notification.count") do
        assert_equal "not_waiting", assert_raises(Requests::Refused) { decline(lessons(:james_wu_request)) }.code
      end
    end

    test "a confirmed lesson cannot be declined" do
      assert_equal "not_waiting", assert_raises(Requests::Refused) { decline(lessons(:marcus_today)) }.code
    end
  end
end
