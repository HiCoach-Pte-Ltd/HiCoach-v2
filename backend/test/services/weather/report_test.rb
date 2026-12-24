require "test_helper"

module Weather
  class ReportTest < ActiveSupport::TestCase
    def coach = coach_profiles(:daniel)

    def report(stopped_at, now: t("2026-12-12 09:25"), lesson: lessons(:marcus_today))
      Report.new(coach, lesson, stopped_at: stopped_at, now: now).call
    end

    def refusal(...) = assert_raises(Requests::Refused) { report(...) }.code

    test "reporting records the decision and tells Marcus; the lesson stays confirmed" do
      r = report(t("2026-12-12 09:20"))
      assert_equal [ 30, 30, 15 ], [ r.played_minutes, r.unplayed_minutes, r.step_minutes ]
      assert_equal [ users(:daniel), t("2026-12-12 09:25"), t("2026-12-12 09:20") ], [ r.reported_by, r.reported_at, r.stopped_at ]
      assert_equal "confirmed", lessons(:marcus_today).reload.status
      n = Notification.find_by!(user: users(:marcus), kind: "weather_reported")
      assert_equal [ lessons(:marcus_today), { "stopped_at" => "2026-12-12T09:20:00+08:00", "played_minutes" => 30, "unplayed_minutes" => 30 } ],
                   [ n.lesson, n.data ]
      assert_equal 0, coach.penalty_points.count
      assert_nil lessons(:marcus_today).cancellation
    end

    test "a time not offered is refused" do
      assert_equal "invalid_time", refusal(t("2026-12-12 09:22"))
      assert_equal "invalid_time", refusal(t("2026-12-12 09:30"))
      assert_equal "invalid_time", refusal(t("2026-12-12 08:55"))
      assert_equal "invalid_time", refusal(nil)
      assert_equal 0, WeatherReport.count
    end

    test "after the lesson's end nothing can be reported" do
      assert_equal "not_reportable", refusal(t("2026-12-12 09:20"), now: t("2026-12-12 10:00"))
    end

    test "before the start nothing can be reported" do
      assert_equal "not_reportable", refusal(t("2026-12-13 08:00"), now: t("2026-12-12 09:25"), lesson: lessons(:priya_next_sunday))
    end

    test "a lesson that is not confirmed cannot be reported" do
      assert_equal "not_reportable", refusal(t("2026-12-12 16:00"), now: t("2026-12-12 16:10"), lesson: lessons(:james_wong_cancelled))
    end

    test "a second report is refused and changes nothing" do
      report(t("2026-12-12 09:20"))
      assert_equal "not_reportable", refusal(t("2026-12-12 09:15"))
      assert_equal [ 1, 1 ], [ WeatherReport.count, Notification.where(kind: "weather_reported").count ]
    end

    test "while a student's own report waits, the coach answers that one and can't make another" do
      lesson = lessons(:marcus_today)
      StudentReport.new(users(:marcus), lesson, stopped_at: t("2026-12-12 09:20"), now: t("2026-12-12 09:25")).call
      error = assert_raises(Requests::Refused) { report(t("2026-12-12 09:15"), now: t("2026-12-12 09:26")) }
      assert_equal "Your student has already reported the weather. Answer that report instead.", error.message
      assert_equal [ 0, "waiting" ], [ WeatherReport.count, StudentWeatherReport.sole.status ]
    end
  end
end
