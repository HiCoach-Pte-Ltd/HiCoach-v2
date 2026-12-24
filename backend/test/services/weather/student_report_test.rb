require "test_helper"

# Lisa reports weather on Chloe's lesson with Daniel, today 11:00 am to 12:00 pm (spec, "Weather
# reports, coach no-show and contests", Joshua, 10 Dec 2026).
module Weather
  class StudentReportTest < ActiveSupport::TestCase
    def lesson = lessons(:chloe_today)

    def report(stopped_at = nil, now:, user: users(:lisa))
      StudentReport.new(user, lesson, stopped_at: stopped_at, now: now).call
    end

    def refusal(...) = assert_raises(Requests::Refused) { report(...) }.code

    test "before the start, the report asks for a weather cancellation and tells Daniel" do
      r = report(now: t("2026-12-12 10:00"))
      assert_equal [ nil, "waiting", users(:lisa), t("2026-12-12 10:00") ], [ r.stopped_at, r.status, r.reported_by, r.reported_at ]
      assert r.before_start?
      n = Notification.find_by!(user: users(:daniel), kind: "student_weather_reported")
      assert_equal [ lesson, { "stopped_at" => nil, "answer_by" => "2026-12-12T13:00:00+08:00" } ], [ n.lesson, n.data ]
      assert_equal "confirmed", lesson.reload.status
    end

    test "a time sent before the start is ignored" do
      assert_nil report(t("2026-12-12 11:00"), now: t("2026-12-12 10:00")).stopped_at
    end

    test "weather can be reported from 1.5 hours before the start" do
      assert_equal "not_reportable", refusal(now: t("2026-12-12 09:29"))
      assert report(now: t("2026-12-12 09:30"))
    end

    test "during the lesson, the report says when weather stopped play" do
      r = report(t("2026-12-12 11:20"), now: t("2026-12-12 11:25"))
      assert_equal t("2026-12-12 11:20"), r.stopped_at
      assert_equal({ "stopped_at" => "2026-12-12T11:20:00+08:00", "answer_by" => "2026-12-12T13:00:00+08:00" },
                   Notification.find_by!(kind: "student_weather_reported").data)
    end

    test "a time not offered is refused" do
      assert_equal "invalid_time", refusal(t("2026-12-12 11:22"), now: t("2026-12-12 11:25"))
      assert_equal "invalid_time", refusal(t("2026-12-12 11:30"), now: t("2026-12-12 11:25"))
      assert_equal "invalid_time", refusal(nil, now: t("2026-12-12 11:25"))
      assert_equal 0, StudentWeatherReport.count
    end

    test "after the lesson's end nothing can be reported" do
      assert_equal "not_reportable", refusal(t("2026-12-12 11:20"), now: t("2026-12-12 12:00"))
    end

    test "a second report is refused and changes nothing" do
      report(now: t("2026-12-12 10:00"))
      assert_equal "not_reportable", refusal(t("2026-12-12 11:20"), now: t("2026-12-12 11:25"))
      assert_equal [ 1, 1 ], [ StudentWeatherReport.count, Notification.where(kind: "student_weather_reported").count ]
    end

    test "while the report waits, Daniel answers it rather than reporting weather himself" do
      report(t("2026-12-12 11:20"), now: t("2026-12-12 11:25"))
      refused = assert_raises(Requests::Refused) do
        Report.new(coach_profiles(:daniel), lesson, stopped_at: t("2026-12-12 11:20"), now: t("2026-12-12 11:30")).call
      end
      assert_equal [ "not_reportable", "Your student has already reported the weather. Answer that report instead." ], [ refused.code, refused.message ]
    end

    test "nothing can be reported once Daniel has reported weather" do
      Report.new(coach_profiles(:daniel), lesson, stopped_at: t("2026-12-12 11:20"), now: t("2026-12-12 11:25")).call
      refute StudentReport.open?(lesson.reload, now: t("2026-12-12 11:30"))
    end
  end
end
