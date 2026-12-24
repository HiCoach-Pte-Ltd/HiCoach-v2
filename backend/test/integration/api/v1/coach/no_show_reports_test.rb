require "test_helper"

# Daniel answers Lisa's report that he didn't show up for Chloe's lesson, today 11:00 am to 12:00 pm.
class CoachNoShowReportsApiTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def path = "/api/v1/coach/lessons/#{lesson.id}"
  def lisa_reports = NoShows::Report.new(users(:lisa), lesson, now: t("2026-12-12 11:12")).call

  def post_answer(answer, as: :daniel, at: "2026-12-12 11:20")
    travel_to(t(at)) { post "#{path}/no_show_report/#{answer}", headers: auth(as) }
  end

  test "the lesson's details show the report and its two answers" do
    lisa_reports
    travel_to(t("2026-12-12 11:20")) { get path, headers: auth(:daniel) }
    body = response.parsed_body
    assert_equal({ "reported_at" => "2026-12-12T11:12:00+08:00", "reported_by" => "Lisa Moh", "answer_by" => "2026-12-13T00:00:00+08:00",
                   "line" => "Lisa reported at 11:12 am that you didn't show up. If you agree, the lesson is cancelled and Lisa isn't " \
                             "charged. You get no penalty point.",
                   "answer_by_line" => "Answer by midnight. If you don't, the lesson is cancelled and you aren't paid." }, body["no_show"])
    assert_includes body["actions"], "agree_no_show"
    assert_includes body["actions"], "decline_no_show"
    assert_not_includes body["actions"], "report_weather"
  end

  test "agreeing cancels the lesson and answers with its details" do
    lisa_reports
    post_answer("agree")
    assert_response :ok
    body = response.parsed_body
    assert_nil body["no_show"]
    assert_equal [ "coach_no_show", "student", nil ], body["cancellation"].values_at("reason", "cancelled_by", "charged_line")
    assert_equal "cancelled", body["lesson"]["status"]
    assert_same_when_sent_again(at: t("2026-12-12 11:21"))
  end

  test "saying he was there keeps the lesson, and the other answer then is refused" do
    lisa_reports
    post_answer("decline")
    assert_response :ok
    assert_equal [ nil, nil ], response.parsed_body.values_at("no_show", "cancellation")
    assert_same_when_sent_again(at: t("2026-12-12 11:21"))
    post_answer("agree", at: "2026-12-12 11:25")
    assert_response :conflict
    assert_equal "not_waiting", response.parsed_body.dig("error", "code")
  end

  test "another coach cannot answer" do
    lisa_reports
    post_answer("agree", as: :other_coach)
    assert_response :not_found
    assert lesson.reload.no_show_report.waiting?
  end
end
