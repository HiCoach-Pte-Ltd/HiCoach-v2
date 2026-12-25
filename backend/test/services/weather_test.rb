require "test_helper"

class WeatherTest < ActiveSupport::TestCase
  test "test_weather_rounds_up_to_the_step" do
    l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 13:00"), ends_at: t("2026-12-12 15:00"))
    assert_equal [ 0, 30, 30, 45, 120 ], %w[13:00 13:20 13:30 13:35 14:50].map { Weather.played_minutes(l, stopped_at: t("2026-12-12 #{_1}"), step_minutes: 15) }
    # the spec's example: stopped at 1:20 pm, 30 minutes played, 1.5 hours back
    assert_equal 90, l.duration_minutes - Weather.played_minutes(l, stopped_at: t("2026-12-12 13:20"), step_minutes: 15)
  end

  test "other steps round the same way and a lesson's length is the most" do
    l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 13:00"), ends_at: t("2026-12-12 14:30"))
    assert_equal [ 20, 60, 90 ], [ 13, 41, 88 ].map { Weather.played_minutes(l, stopped_at: t("2026-12-12 13:00") + _1.minutes, step_minutes: 20) }
    assert_equal 90, Weather.played_minutes(l, stopped_at: t("2026-12-12 14:25"), step_minutes: 60)
  end

  test "what a student reads of the coach's rule before booking, for a lesson and for a class, as the sums are done" do
    assert_equal "If weather stops the lesson, time played rounds up to the next 20 minutes and the rest comes back as credit.", Weather.booking_line(20, "the lesson")
    assert_equal "If weather stops a lesson, time played rounds up to the next hour and the rest comes back as credit.", Weather.booking_line(60, "a lesson")
    assert_equal "If weather stops a class, you pay for the time played, rounded up to the next 30 minutes.", Weather.booking_line(30, "a class")
    whole = WeatherReport::WHOLE_LESSON
    assert_equal "If weather stops the lesson once it has started, the whole lesson counts as played, so no credit comes back.", Weather.booking_line(whole, "the lesson")
    assert_equal "If weather stops the class once it has started, the whole class counts as played, so the price stays the same.", Weather.booking_line(whole, "the class")
  end

  test "with the whole-lesson choice any stop counts the whole lesson, and every time can still be reported" do
    l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 13:00"), ends_at: t("2026-12-12 15:00"))
    whole = WeatherReport::WHOLE_LESSON
    assert_equal [ 120, 120, 120 ], %w[13:00 13:01 14:50].map { Weather.played_minutes(l, stopped_at: t("2026-12-12 #{_1}"), step_minutes: whole) }
    stops = Weather.stop_times(l, now: t("2026-12-12 13:10"), step_minutes: whole)
    assert_equal [ [ 120, 0 ] ] * 3, stops.map { _1.values_at(:played_minutes, :unplayed_minutes) }

    # Nobody reads that 2 hours were played by 1:00 pm.
    l.update!(weather_step_minutes: whole)
    travel_to t("2026-12-12 13:10")
    Weather::StudentReport.new(users(:marcus), l, stopped_at: l.starts_at, now: Time.current).call
    assert_equal "Marcus reported that weather stopped play at 1:00 pm. The whole lesson counts as played.",
                 Coach::LessonDetailLines.student_weather(l.reload.student_weather_report, payer: "Marcus", now: Time.current)
    report = Weather::AnswerStudentReport.new(l, agree: true, now: Time.current, by: coach_profiles(:daniel).user).call && l.reload.weather_report
    line = "Weather stopped play at 1:00 pm. The whole lesson counts as played."
    assert_equal line, Coach::LessonDetailLines.weather(report, payer: "Marcus")
    assert_equal line, Student::LessonPage.new(l, users(:marcus), now: Time.current).weather_line
  end

  test "a lesson keeps the step it was booked with" do
    l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 13:00"), ends_at: t("2026-12-12 15:00"))
    assert_equal 15, Weather.step_minutes_for(l)
    coach_profiles(:daniel).update!(weather_step_minutes: 30)
    assert_equal 15, Weather.step_minutes_for(l.reload)
    later = create_confirmed(learner: :marcus, starts_at: t("2026-12-13 13:00"), ends_at: t("2026-12-13 14:00"), weather_step_minutes: 30)
    assert_equal 30, Weather.step_minutes_for(later)
  end
end
