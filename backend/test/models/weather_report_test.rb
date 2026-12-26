require "test_helper"

class WeatherReportTest < ActiveSupport::TestCase
  def report(lesson: lessons(:marcus_today), played: 30, unplayed: 30, **attributes)
    WeatherReport.new({ lesson: lesson, reported_by: users(:daniel), stopped_at: t("2026-12-12 09:20"), step_minutes: 15,
                        played_minutes: played, unplayed_minutes: unplayed, reported_at: t("2026-12-12 09:25") }.merge(attributes))
  end

  test "a report is valid, once per lesson" do
    assert report.save
    assert_not report.valid?
  end

  test "played and unplayed make the lesson's length" do
    assert_not report(played: 30, unplayed: 40).valid?
    assert_not report(played: -15, unplayed: 75).valid?
  end

  test "the credit the rules give back is the time not played, so a waiver is at most the time played" do
    r = report
    assert_equal [ 30, 30, 30 ], [ r.rules_credit_back_minutes, r.waivable_max_minutes, r.waiver_steps.last ]
    assert_equal [ 5, 10, 15, 20, 25, 30 ], r.waiver_steps
    r.waived_minutes = 35
    assert_not r.valid?
    r.waived_minutes = 30
    assert r.valid?
    assert_equal 60, r.credit_back_minutes
  end

  test "a free lesson gives no credit back and has nothing to waive" do
    lessons(:marcus_today).update!(rate_cents: 0)
    r = report
    assert_equal [ 0, 0, [] ], [ r.rules_credit_back_minutes, r.waivable_max_minutes, r.waiver_steps ]
    assert_not r.waivable?(now: t("2026-12-12 09:30"))
    r.save!
    assert_equal "Weather stopped play at 9:20 am: 30 min played.", Coach::LessonDetailLines.weather(r, payer: "Marcus")
  end

  test "once HiCoach decided what goes back, the report gives no credit of its own and has nothing to waive" do
    r = report.tap(&:save!)
    assert_equal 30, r.rules_credit_back_minutes
    Disagreement.create!(lesson: r.lesson, side: "student", opened_by: r.lesson.payer, opened_at: t("2026-12-12 10:30"), reason: "It rained all hour.",
                         outcome: "refunded", refunded_minutes: 60, refunded_cents: 8000, decided_at: t("2026-12-12 11:00"))
    r = WeatherReport.find(r.id)
    assert_equal [ 0, false ], [ r.rules_credit_back_minutes, r.waivable?(now: t("2026-12-12 09:30")) ]
    assert_equal "Weather stopped play at 9:20 am: 30 min played.", Coach::LessonDetailLines.weather(r, payer: "Marcus")
  end

  test "nothing played leaves nothing to waive" do
    r = report(played: 0, unplayed: 60, stopped_at: t("2026-12-12 09:00"))
    assert_not r.waivable?(now: t("2026-12-12 09:30"))
  end

  test "a waiver can be given until 2 weeks after the lesson ends" do
    r = report
    assert r.waivable?(now: t("2026-12-26 10:00"))
    assert_not r.waivable?(now: t("2026-12-26 10:01"))
  end
end
