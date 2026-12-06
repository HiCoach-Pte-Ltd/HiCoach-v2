require "test_helper"

module Requests
  class DeclineCompetingTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def decline_at(starts_at, ends_at, except: nil)
      DeclineCompeting.call(coach, starts_at: starts_at, ends_at: ends_at, except: except, now: now)
    end

    test "both waiting bookings for the time are declined, with a cancellation and no point" do
      assert_equal [ "James Wu", "Priya Lim" ], decline_at(t("2026-12-15 18:00"), t("2026-12-15 19:00")).sort
      [ lessons(:james_wu_request), lessons(:priya_request) ].each do |l|
        l.reload
        assert_equal [ "declined", "another_booking_accepted", false ], [ l.status, l.cancellation.reason, l.cancellation.charged? ]
      end
      assert_equal 0, PenaltyPoint.count
    end

    test "the request accepted is left alone" do
      assert_equal [ "Priya Lim" ], decline_at(t("2026-12-15 18:00"), t("2026-12-15 19:00"), except: lessons(:james_wu_request))
      assert_equal "waiting_for_coach", lessons(:james_wu_request).reload.status
    end

    test "each payer is told the time they wanted" do
      decline_at(t("2026-12-15 18:30"), t("2026-12-15 19:30"))
      n = Notification.find_by!(user: users(:priya), kind: "time_taken")
      assert_equal [ lessons(:priya_request), "2026-12-15T18:00:00+08:00", "2026-12-15T19:00:00+08:00" ],
                   [ n.lesson, n.data["starts_at"], n.data["ends_at"] ]
    end

    test "a waiting series request competes in any week, and is declined whole" do
      assert_equal [ "Sarah Koh" ], decline_at(t("2027-03-03 19:30"), t("2027-03-03 20:30"))
      assert_equal "declined", recurring_series(:sarah_koh_wednesdays).reload.status
      n = Notification.find_by!(user: users(:sarah_koh), kind: "time_taken")
      assert_equal [ recurring_series(:sarah_koh_wednesdays), "2027-03-03T19:00:00+08:00" ], [ n.recurring_series, n.data["starts_at"] ]
    end

    test "a time before the series request starts does not compete" do
      assert_empty decline_at(t("2026-12-09 19:00"), t("2026-12-09 20:00"))
      assert_equal "waiting_for_coach", recurring_series(:sarah_koh_wednesdays).reload.status
    end

    test "a waiting reschedule request whose new time overlaps is declined; its lesson stays" do
      assert_equal [ "Alex Tan" ], decline_at(t("2026-12-13 07:30"), t("2026-12-13 08:30"))
      request = reschedule_requests(:alex_moves_sunday).reload
      assert_equal [ "declined", now ], [ request.status, request.answered_at ]
      assert_nil request.answered_by
      l = lessons(:alex_next_sunday).reload
      assert_equal [ "confirmed", t("2026-12-13 10:00") ], [ l.status, l.starts_at ]
      assert Notification.exists?(user: users(:alex), kind: "time_taken", lesson: l)
    end

    test "a lesson waiting for the student is cancelled" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-16 09:00"), ends_at: t("2026-12-16 10:00"), status: "waiting_for_student")
      assert_equal [ "Marcus Tan" ], decline_at(t("2026-12-16 09:00"), t("2026-12-16 10:00"))
      assert_equal [ "cancelled", "another_booking_accepted" ], [ link.reload.status, link.cancellation.reason ]
    end

    test "confirmed lessons, touching requests and another coach's requests are left alone" do
      assert_empty decline_at(t("2026-12-15 19:00"), t("2026-12-15 20:00"))
      assert_empty decline_at(t("2026-12-12 09:00"), t("2026-12-12 10:00"))   # Marcus's confirmed lesson
      decline_at(t("2026-12-15 18:00"), t("2026-12-15 19:00"))
      assert_equal "waiting_for_coach", lessons(:mei_nina_request).reload.status
    end
  end
end
