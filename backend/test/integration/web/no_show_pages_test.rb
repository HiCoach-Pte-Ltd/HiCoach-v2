require "test_helper"

# Lisa reports in a browser that Daniel didn't show up for Chloe's lesson, today 11:00 am to 12:00 pm,
# hicoach.app/home/lessons/<id>/no-show (spec, "Weather reports, coach no-show and contests", Joshua,
# 10 Dec 2026).
class WebNoShowPagesTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def lesson_path = "/home/lessons/#{lesson.id}"
  # As the page's HTML writes it.
  LINK = CGI.escapeHTML(Student::LessonPage::NO_SHOW_LABEL).freeze

  def as_lisa(at, &)
    travel_to(t(at)) do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
      yield
    end
  end

  test "before 10 minutes in there is no button, and the page goes back to the lesson" do
    as_lisa("2026-12-12 11:09") do
      get lesson_path
      assert_not_includes response.body, LINK
      get "#{lesson_path}/no-show"
      assert_redirected_to lesson_path
    end
  end

  test "Lisa reads what happens, reports it, and takes it back when Daniel comes" do
    as_lisa("2026-12-12 11:12") do
      get lesson_path
      assert_includes response.body, %(href="#{lesson_path}/no-show">#{LINK})
      get "#{lesson_path}/no-show"
      assert_response :ok
      assert_includes response.body, "Daniel didn&#39;t show up?"
      assert_select ".web-head-line", "Chloe's backhand with Daniel, Sat 12 Dec, 11:00 am"
      assert_includes response.body, "Daniel is asked whether this is right, and can answer until midnight. If Daniel agrees or " \
                                     "doesn&#39;t answer, the lesson is cancelled and nothing is charged."
      assert_includes response.body, "If Daniel says the lesson went ahead, 1 h of credit is used."

      post "#{lesson_path}/no-show"
      assert_redirected_to lesson_path
      follow_redirect!
      assert_includes response.body, "Daniel has your report. Daniel&#39;s answer shows here. To be told at once, get the HiCoach app."
      assert_includes response.body, "You reported that Daniel didn&#39;t show up. Daniel can answer until midnight. " \
                                     "If Daniel doesn&#39;t, the lesson is cancelled and nothing is charged."
      assert_includes response.body, "Daniel is here now"
      assert_not_includes response.body, LINK
      assert_not_includes response.body, "Report weather"

      post "#{lesson_path}/no-show/take_back"
      assert_redirected_to lesson_path
      follow_redirect!
      assert_includes response.body, "Your report is taken back. The lesson goes on as booked."
      assert_not_includes response.body, "Daniel is here now"
      assert_includes response.body, LINK
    end
    assert_equal "withdrawn", lesson.no_show_report.status
  end

  test "a lesson that ends near midnight can be reported: Daniel has an hour after its end to answer" do
    lesson.update!(starts_at: t("2026-12-12 22:30"), ends_at: t("2026-12-12 23:30"))
    as_lisa("2026-12-12 22:45") do
      get "#{lesson_path}/no-show"
      assert_response :ok
      assert_includes response.body, "can answer until Sun 13 Dec, 12:30 am. If Daniel agrees"
      post "#{lesson_path}/no-show"
      follow_redirect!
      assert_includes response.body, "Daniel can answer until Sun 13 Dec, 12:30 am."
    end
  end

  test "after the lesson's end the button says Daniel did come" do
    NoShows::Report.new(users(:lisa), lesson, now: t("2026-12-12 11:12")).call
    as_lisa("2026-12-12 12:30") { get lesson_path }
    assert_includes response.body, "Daniel did come"
  end

  test "Daniel's answers show on the lesson's page" do
    NoShows::Report.new(users(:lisa), lesson, now: t("2026-12-12 11:12")).call
    NoShows::Answer.new(lesson, agree: false, now: t("2026-12-12 11:20"), by: users(:daniel)).call
    as_lisa("2026-12-12 11:30") { get lesson_path }
    assert_includes response.body, "Daniel says the lesson went ahead, so 1 h of credit is used."

    other = lessons(:chloe_dec_19)
    NoShows::Report.new(users(:lisa), other, now: other.starts_at + 12.minutes).call
    NoShows::Answer.new(other, agree: true, now: other.starts_at + 15.minutes, by: users(:daniel)).call
    as_lisa("2026-12-19 13:00") { get "/home/lessons/#{other.id}" }
    assert_includes response.body, "This lesson was cancelled because Daniel didn&#39;t show up. Nothing is charged."
  end

  test "a lesson paid for in the old app never says nothing is charged: HiCoach gives the money back" do
    lesson.update!(paid_in_old_app: true)
    as_lisa("2026-12-12 11:12") { get "#{lesson_path}/no-show" }
    assert_includes response.body, "the lesson is cancelled and HiCoach gives back what was paid for it in the old app."

    NoShows::Report.new(users(:lisa), lesson, now: t("2026-12-12 11:12")).call
    as_lisa("2026-12-12 11:15") { get lesson_path }
    assert_includes response.body, "If Daniel doesn&#39;t, the lesson is cancelled and HiCoach gives back what was paid for it in the old app."
    report = lesson.reload.no_show_report
    assert_includes Coach::LessonDetailLines.no_show(report, payer: "Lisa"), "and HiCoach gives Lisa back what was paid for it in the old app."
    assert_not_includes Coach::LessonDetailLines.no_show_answer_by(report), "you aren't paid"

    NoShows::Answer.new(lesson, agree: true, now: t("2026-12-12 11:20"), by: users(:daniel)).call
    money_back = "It was paid for in the old app, so HiCoach gives the money back."
    as_lisa("2026-12-12 11:30") { get lesson_path }
    assert_includes response.body, "didn&#39;t show up. #{money_back}"
    assert_not_includes response.body, "Nothing is charged"
    assert_includes Notification.where(lesson: lesson, user: users(:lisa), kind: "no_show_accepted").sole.body, money_back
  end

  test "someone else's lesson is not found" do
    marcus = lessons(:marcus_today)
    as_lisa("2026-12-12 09:15") do
      get "/home/lessons/#{marcus.id}/no-show"
      assert_response :not_found
      post "/home/lessons/#{marcus.id}/no-show"
      assert_response :not_found
    end
    assert_nil marcus.no_show_report
  end

  test "with a phone that gets notices, the page says she is told" do
    give_phone(users(:lisa))
    as_lisa("2026-12-12 11:12") do
      post "#{lesson_path}/no-show"
      follow_redirect!
      assert_select ".web-notice", "Daniel has your report. You'll be told when Daniel answers."
    end
  end

  test "a report sent once the lesson is over, or taken back once Daniel has answered, does nothing and says why" do
    as_lisa("2026-12-12 12:01") do
      post "#{lesson_path}/no-show"
      follow_redirect!
      assert_select ".web-error", Copy.refusal("no_show_not_reportable")
    end
    assert_nil lesson.no_show_report

    NoShows::Report.new(users(:lisa), lesson, now: t("2026-12-12 11:12")).call
    NoShows::Answer.new(lesson, agree: false, now: t("2026-12-12 11:20"), by: users(:daniel)).call
    as_lisa("2026-12-12 11:30") do
      post "#{lesson_path}/no-show/take_back"
      follow_redirect!
      assert_select ".web-error", 1
      assert_select ".web-notice", { text: Student::NoShowPage::TAKEN_BACK_NOTICE, count: 0 }
    end
    assert_equal "declined", lesson.reload.no_show_report.status
  end

  test "a free lesson: the page names no price for when Daniel says it went ahead" do
    lesson.update!(rate_cents: 0, reserved_credit_minutes: 0)
    as_lisa("2026-12-12 11:12") { get "#{lesson_path}/no-show" }
    assert_response :ok
    assert_select ".web-lines p", { text: /says the lesson went ahead/, count: 0 }
  end
end
