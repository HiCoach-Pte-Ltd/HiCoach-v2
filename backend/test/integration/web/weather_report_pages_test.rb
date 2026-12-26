require "test_helper"

# Lisa reports weather in a browser on Chloe's lesson with Daniel, today 11:00 am to 12:00 pm,
# hicoach.app/home/lessons/<id>/weather (spec, "Weather reports, coach no-show and contests",
# Joshua, 10 Dec 2026).
class WebWeatherReportPagesTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def lesson_path = "/home/lessons/#{lesson.id}"

  def sign_in_as_lisa
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  def as_lisa(at, &)
    travel_to(t(at)) do
      sign_in_as_lisa
      yield
    end
  end

  test "before 1.5 hours ahead there is no Report weather" do
    as_lisa("2026-12-12 09:29") do
      get lesson_path
      assert_not_includes response.body, "Report weather"
      get "#{lesson_path}/weather"
      assert_redirected_to lesson_path
    end
  end

  test "before the start, Lisa asks Daniel to cancel for the weather" do
    as_lisa("2026-12-12 10:00") do
      get lesson_path
      assert_includes response.body, %(href="#{lesson_path}/weather">Report weather)
      get "#{lesson_path}/weather"
      assert_response :ok
      assert_includes response.body, "Ask Daniel to cancel for the weather?"
      assert_includes response.body, "If Daniel agrees, the lesson is cancelled for the weather. The lesson&#39;s credit is still used, and the whole " \
                                     "1 h comes back as credit for booked or new lessons with Daniel."
      assert_includes response.body, "Daniel can agree or say no until 1:00 pm. If Daniel doesn&#39;t answer by then, your report is accepted."
      assert_includes response.body, "Ask to cancel"
      assert_not_includes response.body, %(name="stopped_at")

      post "#{lesson_path}/weather"
      assert_redirected_to lesson_path
      follow_redirect!
      assert_includes response.body, "Daniel has your weather report. Daniel&#39;s answer shows here. To be told at once, get the HiCoach app."
      assert_includes response.body, "You asked Daniel to cancel for the weather. Daniel can agree or say no until 1:00 pm. " \
                                     "If Daniel doesn&#39;t answer by then, the report is accepted."
      assert_not_includes response.body, "Report weather"
    end
    assert_equal "waiting", lesson.student_weather_report.status
  end

  test "a lesson that a card pays, or pays a part of, says that it is still charged" do
    [ 0, 30 ].each do |credit|
      lesson.update!(reserved_credit_minutes: credit)
      as_lisa("2026-12-12 10:00") do
        get "#{lesson_path}/weather"
        assert_includes response.body, "cancelled for the weather. It is still charged, and the whole 1 h comes back as credit"
      end
      as_lisa("2026-12-12 11:25") do
        get "#{lesson_path}/weather"
        assert_includes response.body, "The lesson is still charged, and the time not played comes back as credit"
      end
    end
  end

  # The trip charge is by card whatever credit covers, but only for a trip that happens (Lessons::Payment#surcharge_cents).
  test "with credit for the lesson and a distance charge, it says before the start that only the credit is used" do
    lesson.update!(reserved_credit_minutes: 60, surcharge_cents: 800)
    with_payments do
      as_lisa("2026-12-12 10:00") do
        get "#{lesson_path}/weather"
        assert_includes response.body, "The lesson&#39;s credit is still used, and the whole 1 h comes back"
      end
      as_lisa("2026-12-12 11:25") do
        get "#{lesson_path}/weather"
        assert_includes response.body, "The lesson is still charged, and the time not played comes back", "the trip happened"
      end
    end
  end

  test "during the lesson, Lisa picks when weather stopped play" do
    as_lisa("2026-12-12 11:25") do
      get "#{lesson_path}/weather"
      assert_response :ok
      assert_includes response.body, "When did weather stop play?"
      assert_includes response.body, "The lesson&#39;s credit is still used, and the time not played comes back as credit for booked or new lessons with Daniel."
      # The time, with what comes back on a line of its own under it.
      times = css_select(".web-time").map { _1.text.squish }
      assert_equal [ "11:00 am 1 h back", "11:05 am 45 min back", "11:10 am 45 min back", "11:15 am 45 min back",
                     "11:20 am 30 min back", "11:25 am 30 min back" ], times
      assert_select ".web-time .web-time-note", "1 h back"
      assert_includes response.body, %(value="2026-12-12T11:20:00+08:00")

      post "#{lesson_path}/weather", params: { stopped_at: "2026-12-12T11:20:00+08:00" }
      assert_redirected_to lesson_path
      follow_redirect!
      assert_includes response.body, "You reported that weather stopped play at 11:20 am."
    end
    assert_equal t("2026-12-12 11:20"), lesson.student_weather_report.stopped_at
  end

  test "a time not offered goes back to the page with the reason" do
    as_lisa("2026-12-12 11:25") do
      post "#{lesson_path}/weather", params: { stopped_at: "2026-12-12T11:22:00+08:00" }
      assert_redirected_to "#{lesson_path}/weather"
      follow_redirect!
      assert_includes response.body, "Weather can&#39;t be reported at that time. Pick one of the times shown."
    end
    assert_nil lesson.student_weather_report
  end

  test "Daniel's answers show on the lesson's page" do
    travel_to(t("2026-12-12 11:25")) { Weather::StudentReport.new(users(:lisa), lesson, stopped_at: t("2026-12-12 11:20"), now: t("2026-12-12 11:25")).call }
    travel_to(t("2026-12-12 11:30")) { Weather::AnswerStudentReport.new(lesson, agree: true, now: t("2026-12-12 11:30"), by: users(:daniel)).call }
    as_lisa("2026-12-12 11:40") { get lesson_path }
    assert_includes response.body, "Weather stopped play at 11:20 am: 30 min played. 0.5 credits refunded, 0.5 left for booked or new lessons with Daniel."
    assert_select ".web-chip", "Stopped by weather"
    # Home's next lesson is the one after it, and this one is still listed, saying so.
    as_lisa("2026-12-12 11:40") { get "/home" }
    assert_select ".web-band-next a[href='#{lesson_path}']", 0
    assert_select ".web-agenda[href='#{lesson_path}']", /Stopped by weather\./
  end

  test "Daniel saying no shows on the lesson's page" do
    travel_to(t("2026-12-12 11:25")) { Weather::StudentReport.new(users(:lisa), lesson, stopped_at: t("2026-12-12 11:20"), now: t("2026-12-12 11:25")).call }
    travel_to(t("2026-12-12 11:30")) { Weather::AnswerStudentReport.new(lesson, agree: false, now: t("2026-12-12 11:30"), by: users(:daniel)).call }
    as_lisa("2026-12-12 11:40") { get lesson_path }
    assert_includes response.body, "Daniel said no to the weather report, so 1 h of credit is used."
  end

  test "Daniel saying no before the lesson starts says it goes ahead as booked" do
    travel_to(t("2026-12-12 10:00")) { Weather::StudentReport.new(users(:lisa), lesson, stopped_at: nil, now: t("2026-12-12 10:00")).call }
    travel_to(t("2026-12-12 10:10")) { Weather::AnswerStudentReport.new(lesson, agree: false, now: t("2026-12-12 10:10"), by: users(:daniel)).call }
    as_lisa("2026-12-12 10:20") { get lesson_path }
    assert_includes response.body, "Daniel said no to the weather report, so the lesson goes ahead as booked."
    assert_not_includes response.body, "credit is used"
  end

  test "a weather cancellation says what it costs and gives back" do
    travel_to(t("2026-12-12 10:00")) { Weather::StudentReport.new(users(:lisa), lesson, stopped_at: nil, now: t("2026-12-12 10:00")).call }
    travel_to(t("2026-12-12 10:10")) { Weather::AnswerStudentReport.new(lesson, agree: true, now: t("2026-12-12 10:10"), by: users(:daniel)).call }
    as_lisa("2026-12-12 10:20") { get lesson_path }
    assert_includes response.body, "Daniel cancelled this lesson for the weather on Sat 12 Dec. Nothing is charged to your card. " \
                                   "1 credit refunded, 1 left for booked or new lessons with Daniel."
  end

  test "someone else's lesson is not found" do
    as_lisa("2026-12-12 09:25") do
      get "/home/lessons/#{lessons(:marcus_today).id}/weather"
      assert_response :not_found
      post "/home/lessons/#{lessons(:marcus_today).id}/weather", params: { stopped_at: "2026-12-12T09:20:00+08:00" }
      assert_response :not_found
    end
    assert_nil lessons(:marcus_today).student_weather_report
  end

  test "with a phone that gets notices, the page says she is told" do
    give_phone(users(:lisa))
    as_lisa("2026-12-12 11:25") do
      post "#{lesson_path}/weather", params: { stopped_at: "2026-12-12T11:20:00+08:00" }
      follow_redirect!
      assert_select ".web-notice", "Daniel has your weather report. You'll be told when Daniel answers."
    end
  end

  test "a free lesson: no credit is promised, before the start or beside the times" do
    lesson.update!(rate_cents: 0, reserved_credit_minutes: 0)
    as_lisa("2026-12-12 10:00") do
      get "#{lesson_path}/weather"
      assert_select ".web-lines p", "If Daniel agrees, the lesson is cancelled for the weather. Nothing is charged."
    end
    as_lisa("2026-12-12 11:25") do
      get "#{lesson_path}/weather"
      assert_select ".web-lines p", "This lesson is free, so no credit comes back."
      assert_select ".web-time", 6
      assert_select ".web-time-note", 0
    end
  end

  test "a promo code that pays all of it: nothing is charged, and the credit for the time not played still comes back" do
    lesson.update!(reserved_credit_minutes: 0, promo_code: PromoCode.create!(code: "FREE4", percent_off: 100))
    as_lisa("2026-12-12 11:25") { get "#{lesson_path}/weather" }
    assert_select ".web-lines p", "Nothing is charged, and the time not played comes back as credit for booked or new lessons with Daniel."
  end

  test "a coach who counts the whole lesson: the page says that nothing comes back" do
    lesson.update!(weather_step_minutes: WeatherReport::WHOLE_LESSON)
    as_lisa("2026-12-12 11:25") do
      get "#{lesson_path}/weather"
      assert_select ".web-lines p", "Daniel counts the whole lesson as played when weather stops it, so no credit comes back."
    end
  end

  test "a time has to be picked before the report goes, and none sent says so" do
    as_lisa("2026-12-12 11:25") do
      get "#{lesson_path}/weather"
      assert_select "input[name=stopped_at][required]"
      post "#{lesson_path}/weather"
      follow_redirect!
      assert_select ".web-error", "Weather can't be reported at that time. Pick one of the times shown."
    end
    assert_nil lesson.student_weather_report
  end
end
