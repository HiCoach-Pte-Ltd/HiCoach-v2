require "test_helper"

# Reporting weather in the app (piece A10, 1, server part): hicoach.app/home/lessons/<id>/weather as JSON,
# through Weather::StudentReport and Student::WeatherPage's sentences. Sat 12 Dec 2026: Lisa Moh pays for her
# daughter Chloe's lesson with Daniel today, 11:00 am to 12:00 pm, with 1 h of credit. Weather can be reported
# from 9:30 am until 12:00 pm. Tom Lee is Chloe's father; Marcus and Alex are other families.
class StudentWeatherApiTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def path(of = lesson) = "/api/v1/student/lessons/#{of.id}/weather"

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def screen(of = lesson, headers: auth(:lisa))
    get path(of), headers: headers
    body
  end

  def report(stopped_at = nil, of = lesson, headers: auth(:lisa))
    post path(of), params: { stopped_at: stopped_at }.compact, headers: headers, as: :json
    body
  end

  def lesson_screen(headers: auth(:lisa))
    get "/api/v1/student/lessons/#{lesson.id}", headers: headers
    body
  end

  # Everything a report and the coach's answer can change: the reports, the weather that stopped the lesson or
  # cancelled it, the credit given and used, card payments and who was told.
  def changed
    [ StudentWeatherReport.order(:id).pluck(:lesson_id, :status, :stopped_at), WeatherReport.order(:id).pluck(:lesson_id, :unplayed_minutes),
      Cancellation.order(:id).pluck(:lesson_id, :reason), CreditBatch.order(:id).pluck(:payer_id, :source, :minutes),
      CreditUse.order(:id).pluck(:lesson_id, :minutes, :status), CardPayment.order(:id).pluck(:lesson_id, :status, :amount_cents),
      Notification.order(:id).pluck(:user_id, :kind), lesson.reload.status ]
  end

  def waiting_line(who = "You")
    "#{who} reported that weather stopped play at 11:20 am. Daniel can agree or say no until 1:00 pm. " \
      "If Daniel doesn't answer by then, the report is accepted."
  end

  def tom_headers
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  test "the lesson's screen offers Report weather only from 1.5 hours before the lesson until it ends" do
    travel_to t("2026-12-12 09:29")
    assert_nil lesson_screen["report_weather"]
    screen
    assert_equal [ 409, "not_reportable", "Weather can be reported once for a lesson, from 1.5 hours before it starts until it ends." ],
                 [ response.status, *error ]

    travel_to t("2026-12-12 09:30")
    assert_equal({ "label" => "Report weather", "api_path" => path }, lesson_screen["report_weather"])
    assert_equal({ "message" => "Message", "coach_page" => "Daniel's page", "move" => "Move lesson", "cancel" => "Cancel lesson", "take_back" => nil, "no_moves_line" => nil }, body["buttons"])

    travel_to t("2026-12-12 11:55")
    assert_equal path, lesson_screen.dig("report_weather", "api_path")

    travel_to t("2026-12-12 12:00")
    assert_nil lesson_screen["report_weather"]
    screen
    assert_equal [ 409, "not_reportable" ], [ response.status, error.first ]
    report("2026-12-12T11:20:00+08:00")
    assert_equal [ 409, "not_reportable" ], [ response.status, error.first ]
    assert_equal 0, StudentWeatherReport.count
  end

  test "before the start: Lisa asks Daniel to cancel for the weather, in hicoach.app's words" do
    travel_to t("2026-12-12 10:00")
    get lesson_screen["report_weather"]["api_path"], headers: auth(:lisa)
    assert_response :ok
    assert_equal [ lesson.id, "Today, 11:00 am", "Chloe's backhand with Daniel", "Chloe, 1 h", "Daniel" ],
                 body.values_at("id", "when", "about", "who").push(body.dig("coach", "first_name"))
    assert_equal [ "Ask Daniel to cancel for the weather?", true, [], "Ask to cancel", "Back to the lesson" ],
                 body.values_at("title", "before_start", "choices", "button", "back_label")
    assert_equal [ "If Daniel agrees, the lesson is cancelled for the weather. The lesson's credit is still used, and the whole 1 h comes back as " \
                   "credit for booked or new lessons with Daniel.",
                   "Daniel can agree or say no until 1:00 pm. If Daniel doesn't answer by then, your report is accepted." ], body["intro_lines"]

    report
    assert_response :ok
    assert_equal "Daniel has your weather report. You'll be told when Daniel answers.", body["notice"]
    assert_equal [ lesson.id, "Booked", nil ], [ body.dig("lesson", "id"), body.dig("lesson", "status"), body.dig("lesson", "report_weather") ]
    assert_includes body.dig("lesson", "lines"), "You asked Daniel to cancel for the weather. Daniel can agree or say no until 1:00 pm. " \
                                                 "If Daniel doesn't answer by then, the report is accepted."
    assert_equal [ nil, "waiting", users(:lisa) ], lesson.student_weather_report.then { [ _1.stopped_at, _1.status, _1.reported_by ] }
  end

  test "during the lesson: the times play could have stopped, and the report at the time picked" do
    travel_to t("2026-12-12 11:25")
    screen
    assert_response :ok
    assert_matches_example "student_weather.json", body
    assert_equal [ "When did weather stop play?", false, "Report weather" ], body.values_at("title", "before_start", "button")
    assert_equal "The lesson's credit is still used, and the time not played comes back as credit for booked or new lessons with Daniel.", body["intro_lines"].first
    assert_equal [ [ "2026-12-12T11:00:00+08:00", "11:00 am · 1 h back" ], [ "2026-12-12T11:05:00+08:00", "11:05 am · 45 min back" ],
                   [ "2026-12-12T11:20:00+08:00", "11:20 am · 30 min back" ], [ "2026-12-12T11:25:00+08:00", "11:25 am · 30 min back" ] ],
                 body["choices"].values_at(0, 1, 4, 5).map { _1.values_at("value", "label") }

    report("2026-12-12T11:20:00+08:00")
    assert_response :ok
    assert_matches_example "student_weather_sent.json", body
    assert_includes body.dig("lesson", "lines"), waiting_line
    assert_nil body.dig("lesson", "report_weather")
    assert_equal t("2026-12-12 11:20"), lesson.student_weather_report.stopped_at
    assert_equal 1, Notification.where(user: users(:daniel), kind: "student_weather_reported").count
  end

  test "sent twice by a bad connection: it answers as the first time, and nothing is reported, told or credited twice" do
    travel_to t("2026-12-12 11:25")
    report("2026-12-12T11:20:00+08:00")
    assert_response :ok
    assert_same_when_sent_again
    before = changed

    report("2026-12-12T11:15:00+08:00")
    assert_equal [ 409, "not_reportable", "Weather can be reported once for a lesson, from 1.5 hours before it starts until it ends." ],
                 [ response.status, *error ]
    assert_equal before, changed

    # Daniel agrees in his app; the credit for the time not played comes once, and a late resend changes nothing.
    travel_to t("2026-12-12 11:30")
    post "/api/v1/coach/lessons/#{lesson.id}/weather_report/agree", headers: auth(:daniel), as: :json
    assert_response :ok
    assert_same_when_sent_again
    assert_equal [ [ users(:lisa).id, "weather", 30 ] ], CreditBatch.where(source: "weather").pluck(:payer_id, :source, :minutes)
    before = changed
    report("2026-12-12T11:20:00+08:00")
    assert_equal [ 409, "not_reportable" ], [ response.status, error.first ]
    assert_equal before, changed
  end

  test "Daniel sees the report to answer in his app, and Lisa's lesson then says what he answered" do
    travel_to t("2026-12-12 11:25")
    report("2026-12-12T11:20:00+08:00")

    travel_to t("2026-12-12 11:30")
    get "/api/v1/coach/lessons/#{lesson.id}", headers: auth(:daniel)
    assert_equal [ "2026-12-12T11:20:00+08:00", "Lisa Moh",
                   "Lisa reported that weather stopped play at 11:20 am: 30 min played. If you agree, Lisa gets 30 min of credit back. Your earnings for this lesson don't change." ],
                 body["student_weather"].values_at("stopped_at", "reported_by", "line")
    assert_includes body["actions"], "agree_weather"
    post "/api/v1/coach/lessons/#{lesson.id}/weather_report/agree", headers: auth(:daniel), as: :json
    assert_response :ok

    travel_to t("2026-12-12 11:40")
    assert_includes lesson_screen["lines"], "Weather stopped play at 11:20 am: 30 min played. 0.5 credits refunded, 0.5 left for booked or new lessons with Daniel."
    assert_nil body["report_weather"]
    # The lesson is still charged at its end, but nobody plays: it isn't "Booked", or Home's next lesson.
    assert_equal [ "Stopped by weather", false ], body.values_at("status", "booked")
    get "/api/v1/student/home", headers: auth(:lisa)
    assert_not_equal lesson.id, body.dig("next_lesson", "id")
    get "/api/v1/student/lessons", headers: auth(:lisa)
    assert_equal "Stopped by weather.", body["lessons"].find { _1["id"] == lesson.id }["line"]

    lesson.update!(status: "completed")
    travel_to t("2026-12-12 13:00")
    assert_equal "Stopped by weather", lesson_screen["status"]
  end

  test "Daniel saying no shows on Lisa's lesson" do
    travel_to t("2026-12-12 11:25")
    report("2026-12-12T11:20:00+08:00")
    travel_to t("2026-12-12 11:30")
    post "/api/v1/coach/lessons/#{lesson.id}/weather_report/decline", headers: auth(:daniel), as: :json
    assert_response :ok
    assert_same_when_sent_again
    assert_includes lesson_screen["lines"], "Daniel said no to the weather report, so 1 h of credit is used." \
                                           " If you disagree, you can report it for 48 hours after the lesson."
    assert_nil body["report_weather"]

    # What HiCoach gives back on a disagreement is said by the decision, not beside "credit is used".
    decided = { lesson: lesson, side: "student", opened_by: users(:lisa), opened_at: Time.current, reason: "He came late.",
                decided_at: Time.current, decided_by: users(:marcus), decision: "He was late." }
    log = Disagreement.create!(**decided, outcome: "unchanged")
    assert_includes lesson_screen["lines"], "Daniel said no to the weather report, so 1 h of credit is used."
    log.update!(outcome: "refunded", refunded_minutes: 30, refunded_credit_minutes: 30)
    assert_not_includes lesson_screen["lines"].join(" "), "credit is used"
  end

  test "Daniel stopping the lesson after saying no to Lisa's report: her lesson says what stopped it" do
    travel_to t("2026-12-12 11:12")
    report("2026-12-12T11:10:00+08:00")
    travel_to t("2026-12-12 11:15")
    post "/api/v1/coach/lessons/#{lesson.id}/weather_report/decline", headers: auth(:daniel), as: :json
    assert_response :ok

    travel_to t("2026-12-12 11:35")
    post "/api/v1/coach/lessons/#{lesson.id}/weather_report", params: { stopped_at: "2026-12-12T11:30:00+08:00" }, headers: auth(:daniel), as: :json
    assert_response :created
    assert_includes lesson_screen["lines"], "Weather stopped play at 11:30 am: 30 min played. 0.5 credits refunded, 0.5 left for booked or new lessons with Daniel."
    assert_not_includes body["lines"].join(" "), "credit is used"
  end

  test "Daniel saying no before the lesson starts says on Lisa's lesson that it goes ahead as booked" do
    travel_to t("2026-12-12 10:00")
    report
    travel_to t("2026-12-12 10:10")
    post "/api/v1/coach/lessons/#{lesson.id}/weather_report/decline", headers: auth(:daniel), as: :json
    assert_response :ok
    assert_includes lesson_screen["lines"], "Daniel said no to the weather report, so the lesson goes ahead as booked."
    assert_not_includes body["lines"].join(" "), "credit is used"
  end

  test "Daniel agreeing before the start cancels the lesson for the weather, and Lisa's lesson says so" do
    travel_to t("2026-12-12 10:00")
    report
    travel_to t("2026-12-12 10:10")
    post "/api/v1/coach/lessons/#{lesson.id}/weather_report/agree", headers: auth(:daniel), as: :json
    assert_response :ok
    travel_to t("2026-12-12 10:20")
    assert_equal "Cancelled", lesson_screen["status"]
    assert_includes body["lines"], "Daniel cancelled this lesson for the weather on Sat 12 Dec. Nothing is charged to your card. " \
                                   "1 credit refunded, 1 left for booked or new lessons with Daniel."
  end

  test "Tom, Chloe's father, can report too, and Lisa's lesson says it was Tom" do
    travel_to t("2026-12-12 11:25")
    headers = tom_headers
    assert_equal "When did weather stop play?", screen(headers: headers)["title"]
    report("2026-12-12T11:20:00+08:00", headers: headers)
    assert_response :ok
    assert_includes body.dig("lesson", "lines"), waiting_line
    assert_includes lesson_screen["lines"], waiting_line("Tom")
  end

  test "a time not offered, or one that can't be read, is refused and nothing is reported; a NUL in the time is dropped" do
    travel_to t("2026-12-12 11:25")
    [ "2026-12-12T11:22:00+08:00", "2026-12-12T11:30:00+08:00", "not a time", "", 5, [ "2026-12-12T11:20:00+08:00" ], nil ].each do |value|
      post path, params: { stopped_at: value }, headers: auth(:lisa), as: :json
      assert_equal [ 422, "invalid_time", "Weather can't be reported at that time. Pick one of the times shown." ], [ response.status, *error ],
                   "stopped_at #{value.inspect}"
    end
    assert_equal 0, StudentWeatherReport.count

    report("2026-12-12T11:20:00+08:00\u0000")
    assert_response :ok
    assert_equal t("2026-12-12 11:20"), lesson.student_weather_report.stopped_at
  end

  test "weather Daniel already reported can't be reported again" do
    travel_to t("2026-12-12 11:25")
    Weather::Report.new(coach_profiles(:daniel), lesson, stopped_at: t("2026-12-12 11:20"), now: Time.current).call
    assert_nil lesson_screen["report_weather"]
    screen
    assert_equal [ 409, "not_reportable" ], [ response.status, error.first ]
    report("2026-12-12T11:20:00+08:00")
    assert_equal [ 409, "not_reportable" ], [ response.status, error.first ]
    assert_equal 0, StudentWeatherReport.count
  end

  test "another family's lesson, a coach's login and an id that is no lesson are not found; signed out is 401" do
    travel_to t("2026-12-12 09:25")
    get path(lessons(:marcus_today)), headers: auth(:lisa)
    assert_equal [ 404, "not_found" ], [ response.status, error.first ]
    report("2026-12-12T09:20:00+08:00", lessons(:marcus_today))
    assert_equal [ 404, "not_found" ], [ response.status, error.first ]

    travel_to t("2026-12-12 11:25")
    [ :alex, :daniel ].each do |name|
      get path, headers: auth(name)
      assert_equal [ 404, "not_found" ], [ response.status, error.first ], name
      report("2026-12-12T11:20:00+08:00", headers: auth(name))
      assert_equal [ 404, "not_found" ], [ response.status, error.first ], name
    end
    get "/api/v1/student/lessons/#{SecureRandom.uuid}/weather", headers: auth(:lisa)
    assert_response :not_found
    get path
    assert_response :unauthorized
    post path, params: { stopped_at: "2026-12-12T11:20:00+08:00" }, as: :json
    assert_response :unauthorized
    assert_equal 0, StudentWeatherReport.count
  end
end
