require "test_helper"

module Requests
  class DeclineSeriesTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def sarah_koh = recurring_series(:sarah_koh_wednesdays)

    def decline(series = sarah_koh, at: now)
      DeclineSeries.new(coach, series, now: at).call
    end

    test "declining Sarah Koh's Wednesdays: declined, no lessons, no point, other requests left waiting" do
      assert_no_difference([ "Lesson.count", "Cancellation.count", "PenaltyPoint.count" ]) do
        assert_equal sarah_koh, decline
      end
      assert_equal "declined", sarah_koh.reload.status
      assert_equal 3, Coach::Requests.waiting_count(coach)
    end

    test "Sarah Koh is told, with the first time asked for" do
      decline
      n = Notification.find_by!(user: users(:sarah_koh), kind: "series_declined")
      assert_equal [ sarah_koh, "2026-12-16T19:00:00+08:00", "2026-12-16T20:00:00+08:00" ],
                   [ n.recurring_series, n.data["starts_at"], n.data["ends_at"] ]
    end

    test "a lesson waiting as part of the series request is declined with it" do
      waiting = create_request(learner: :sarah_koh, starts_at: t("2026-12-16 19:00"), ends_at: t("2026-12-16 20:00"),
                               recurring_series: sarah_koh, series_usual_starts_at: t("2026-12-16 19:00"), created_via: "series")
      decline
      assert_equal "declined", waiting.reload.status
      assert_nil waiting.cancellation
    end

    test "too late at the first lesson's deadline" do
      assert_equal "too_late", assert_raises(Requests::Refused) { decline(at: t("2026-12-16 18:00")) }.code
    end

    test "test_second_call_changes_nothing" do
      decline
      assert_no_difference("Notification.count") do
        assert_equal "not_waiting", assert_raises(Requests::Refused) { decline }.code
      end
    end

    test "an active series is not waiting" do
      assert_equal "not_waiting", assert_raises(Requests::Refused) { decline(recurring_series(:ravi_mondays)) }.code
    end
  end
end
