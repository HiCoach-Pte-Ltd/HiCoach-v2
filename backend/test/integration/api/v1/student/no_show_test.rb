require "test_helper"

# "My coach didn't show up" in the app (piece A10, 2, server part): hicoach.app/home/lessons/<id>/no-show as JSON,
# through NoShows::Report and NoShows::TakeBack and Student::NoShowPage's sentences. Sat 12 Dec 2026: Lisa Moh pays
# for her daughter Chloe's lesson with Daniel today, 11:00 am to 12:00 pm, with 1 h of credit. A no-show can be
# reported from 11:10 am until 12:00 pm; Daniel can answer until midnight. Tom Lee is Chloe's father; Marcus and
# Alex are other families.
class StudentNoShowApiTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def path(of = lesson) = "/api/v1/student/lessons/#{of.id}/no_show"
  def take_back_path(of = lesson) = "#{path(of)}/take_back"

  NOT_REPORTABLE = [ 409, "not_reportable", "You can report once that your coach didn't show up, from 10 minutes into the lesson until it ends." ].freeze
  NOT_WAITING = [ 409, "not_waiting", "That report has already been answered, or it was taken back." ].freeze
  WAITING_LINE = "reported that Daniel didn't show up. Daniel can answer until midnight. If Daniel doesn't, the lesson is cancelled " \
                 "and nothing is charged.".freeze

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def screen(of = lesson, headers: auth(:lisa))
    get path(of), headers: headers
    body
  end

  def report(of = lesson, headers: auth(:lisa))
    post path(of), headers: headers, as: :json
    body
  end

  def take_back(of = lesson, headers: auth(:lisa))
    post take_back_path(of), headers: headers, as: :json
    body
  end

  def lesson_screen(headers: auth(:lisa))
    get "/api/v1/student/lessons/#{lesson.id}", headers: headers
    body
  end

  def answer(answer)
    post "/api/v1/coach/lessons/#{lesson.id}/no_show_report/#{answer}", headers: auth(:daniel), as: :json
    assert_response :ok
  end

  # Everything a report, taking it back and the coach's answer can change: the report, the cancellation, the credit
  # reserved, used and given back, card payments and who was told.
  def changed
    [ NoShowReport.order(:id).pluck(:lesson_id, :status, :reported_by_id, :reported_at, :answered_at), Cancellation.order(:id).pluck(:lesson_id, :reason),
      CreditBatch.order(:id).map { [ _1.payer_id, _1.source, _1.left_minutes ] }, CreditUse.order(:id).pluck(:lesson_id, :minutes, :status),
      CardPayment.order(:id).pluck(:lesson_id, :status, :amount_cents), Notification.order(:id).pluck(:user_id, :kind), lesson.reload.status ]
  end

  # Lisa's hour of package credit with Daniel, reserved for the lesson that morning as booking does (the sample
  # lesson has the number written straight on); the batch.
  def reserve_credit
    travel_to t("2026-12-12 08:45")
    lesson.update_columns(reserved_credit_minutes: 0)
    batch = give_credit(users(:lisa), 60)
    Credits::Settle.new(lesson, now: Time.current).call
    assert_equal [ [ 60, "reserved" ] ], CreditUse.where(lesson: lesson).pluck(:minutes, :status)
    batch
  end

  def tom_headers
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  test "the lesson's screen offers My coach didn't show up only from 10 minutes into the lesson until it ends" do
    travel_to t("2026-12-12 11:09")
    assert_equal [ nil, nil ], lesson_screen.values_at("report_no_show", "take_back_no_show")
    assert_equal "Report weather", body.dig("report_weather", "label")
    screen
    assert_equal NOT_REPORTABLE, [ response.status, *error ]
    report
    assert_equal NOT_REPORTABLE, [ response.status, *error ]

    travel_to t("2026-12-12 11:10")
    assert_equal({ "label" => "My coach didn't show up", "api_path" => path }, lesson_screen["report_no_show"])
    assert_nil body["take_back_no_show"]

    travel_to t("2026-12-12 11:59")
    assert_equal path, lesson_screen.dig("report_no_show", "api_path")

    travel_to t("2026-12-12 12:00")
    assert_nil lesson_screen["report_no_show"]
    screen
    assert_equal NOT_REPORTABLE, [ response.status, *error ]
    report
    assert_equal NOT_REPORTABLE, [ response.status, *error ]
    assert_equal 0, NoShowReport.count
  end

  test "the screen is hicoach.app's page: the lesson's top, the question, the charge, until when Daniel can answer" do
    travel_to t("2026-12-12 11:12")
    get lesson_screen["report_no_show"]["api_path"], headers: auth(:lisa)
    assert_response :ok
    assert_matches_example "student_no_show.json", body
    assert_equal [ lesson.id, "Today, 11:00 am", "Chloe's backhand with Daniel", "Chloe, 1 h", "Daniel" ],
                 body.values_at("id", "when", "about", "who").push(body.dig("coach", "first_name"))
    assert_equal [ "Daniel didn't show up?", "Yes, report it", "Back to the lesson" ], body.values_at("title", "button", "back_label")
    assert_equal [ "Daniel is asked whether this is right, and can answer until midnight. If Daniel agrees or doesn't answer, the " \
                   "lesson is cancelled and nothing is charged.",
                   "If Daniel says the lesson went ahead, 1 h of credit is used.",
                   "If Daniel turns out to be late, you can take this back." ], body["intro_lines"]
    assert_equal 0, NoShowReport.count
  end

  test "Lisa reports it: hicoach.app's notice, and the lesson says it waits for Daniel, with Daniel is here now" do
    travel_to t("2026-12-12 11:12")
    report
    assert_response :ok
    assert_matches_example "student_no_show_sent.json", body
    assert_equal "Daniel has your report. You'll be told when Daniel answers.", body["notice"]
    lesson_json = body["lesson"]
    assert_equal [ lesson.id, "Booked", nil, nil ], lesson_json.values_at("id", "status", "report_no_show", "report_weather")
    assert_includes lesson_json["lines"], "You #{WAITING_LINE}"
    assert_equal({ "label" => "Daniel is here now", "api_path" => take_back_path }, lesson_json["take_back_no_show"])
    assert_equal [ "waiting", users(:lisa), t("2026-12-12 11:12") ], lesson.no_show_report.then { [ _1.status, _1.reported_by, _1.reported_at ] }
    assert_equal 1, Notification.where(user: users(:daniel), kind: "no_show_reported").count
    assert_equal lesson_json, lesson_screen
  end

  test "sent twice by a bad connection: it answers as the first time, and nothing is reported or told twice" do
    reserve_credit
    travel_to t("2026-12-12 11:12")
    report
    assert_response :ok
    assert_same_when_sent_again(at: t("2026-12-12 11:13"))
    tom = tom_headers
    before = changed

    # Tom, who didn't report it, reads that it is reported.
    report(headers: tom)
    assert_equal NOT_REPORTABLE, [ response.status, *error ]
    screen
    assert_equal NOT_REPORTABLE, [ response.status, *error ]
    assert_equal before, changed
  end

  test "taken back while Daniel comes: the lesson goes on as booked, and Lisa can report again" do
    travel_to t("2026-12-12 11:12")
    report
    get body.dig("lesson", "take_back_no_show", "api_path").delete_suffix("/take_back"), headers: auth(:lisa)
    assert_equal NOT_REPORTABLE, [ response.status, *error ]

    travel_to t("2026-12-12 11:14")
    take_back
    assert_response :ok
    assert_matches_example "student_no_show_taken_back.json", body
    assert_equal "Your report is taken back. The lesson goes on as booked.", body["notice"]
    assert_equal [ "Booked", nil ], body["lesson"].values_at("status", "take_back_no_show")
    assert_equal path, body.dig("lesson", "report_no_show", "api_path")
    assert_equal "Report weather", body.dig("lesson", "report_weather", "label")
    assert_not body.dig("lesson", "lines").any? { _1.include?(WAITING_LINE) }
    assert_equal "withdrawn", lesson.no_show_report.status
    assert_equal 1, Notification.where(user: users(:daniel), kind: "no_show_withdrawn").count

    travel_to t("2026-12-12 11:30")
    report
    assert_response :ok
    assert_equal "waiting", lesson.reload.no_show_report.status
  end

  test "after the lesson's end the take-back reads Daniel did come, and works until Daniel answers" do
    travel_to t("2026-12-12 11:50")
    report
    travel_to t("2026-12-12 12:30")
    assert_equal({ "label" => "Daniel did come", "api_path" => take_back_path }, lesson_screen["take_back_no_show"])
    assert_nil body["report_no_show"]
    take_back
    assert_response :ok
    assert_equal [ "Ended", nil, nil ], body["lesson"].values_at("status", "report_no_show", "take_back_no_show")
    assert_equal "withdrawn", lesson.no_show_report.status
  end

  test "taken back twice: it answers as the first time and nothing changes" do
    reserve_credit
    travel_to t("2026-12-12 11:12")
    report
    travel_to t("2026-12-12 11:14")
    take_back
    assert_response :ok
    assert_equal [ [ 60, "reserved" ] ], CreditUse.where(lesson: lesson).pluck(:minutes, :status)

    assert_same_when_sent_again
    assert_equal 1, Notification.where(user: users(:daniel), kind: "no_show_withdrawn").count
  end

  test "nothing to take back: none was reported, or Daniel has answered" do
    travel_to t("2026-12-12 11:12")
    take_back
    assert_equal NOT_WAITING, [ response.status, *error ]

    report
    travel_to t("2026-12-12 11:20")
    answer("decline")
    before = changed
    take_back
    assert_equal NOT_WAITING, [ response.status, *error ]
    assert_equal before, changed
  end

  test "Daniel sees the report to answer in his app; he agrees, and Lisa's lesson is cancelled with nothing charged" do
    batch = reserve_credit

    travel_to t("2026-12-12 11:12")
    report
    travel_to t("2026-12-12 11:20")
    get "/api/v1/coach/lessons/#{lesson.id}", headers: auth(:daniel)
    assert_equal [ "Lisa Moh", "Lisa reported at 11:12 am that you didn't show up. If you agree, the lesson is cancelled and Lisa isn't " \
                               "charged. You get no penalty point." ], body["no_show"].values_at("reported_by", "line")
    assert_includes body["actions"], "agree_no_show"
    answer("agree")

    travel_to t("2026-12-12 11:30")
    assert_equal "Cancelled", lesson_screen["status"]
    assert_includes body["lines"], "This lesson was cancelled because Daniel didn't show up. Nothing is charged. " \
                                   "1 credit refunded, 1 left."
    assert_equal [ nil, nil, nil ], body.values_at("report_no_show", "take_back_no_show", "report_weather")
    assert_equal [ "coach_no_show" ], Cancellation.where(lesson: lesson).pluck(:reason)
    assert_equal [ [ 60, "returned" ] ], CreditUse.where(lesson: lesson).pluck(:minutes, :status)
    assert_equal 60, batch.reload.left_minutes
    assert_not CardPayment.where(lesson: lesson).exists?
    assert_equal 1, Notification.where(user: users(:lisa), kind: "no_show_accepted").count
    take_back
    assert_equal NOT_WAITING, [ response.status, *error ]
  end

  test "Daniel says he was there: Lisa's lesson stays booked and says her credit is used" do
    travel_to t("2026-12-12 11:12")
    report
    travel_to t("2026-12-12 11:20")
    answer("decline")

    travel_to t("2026-12-12 11:30")
    assert_equal "Booked", lesson_screen["status"]
    assert_includes body["lines"], "Daniel says the lesson went ahead, so 1 h of credit is used." \
                                   " If you disagree, you can report it for 48 hours after the lesson."
    assert_equal [ nil, nil ], body.values_at("report_no_show", "take_back_no_show")
    assert_equal 1, Notification.where(user: users(:lisa), kind: "no_show_declined").count
    report
    assert_equal NOT_REPORTABLE, [ response.status, *error ]

    # Once the lesson has ended, Report is there and the line needn't say so.
    travel_to t("2026-12-12 12:05")
    assert_includes lesson_screen["lines"], "Daniel says the lesson went ahead, so 1 h of credit is used."
    assert_equal "Report", body.dig("report_disagreement", "label")

    # What HiCoach gives back on a disagreement is said by the decision, not beside "credit is used".
    decided = { lesson: lesson, side: "student", opened_by: users(:lisa), opened_at: Time.current, reason: "He came late.",
                decided_at: Time.current, decided_by: users(:marcus), decision: "He was late." }
    log = Disagreement.create!(**decided, outcome: "unchanged")
    assert_includes lesson_screen["lines"], "Daniel says the lesson went ahead, so 1 h of credit is used."
    log.update!(outcome: "refunded", refunded_minutes: 30, refunded_credit_minutes: 30)
    assert_not_includes lesson_screen["lines"].join(" "), "credit is used"
  end

  test "Tom, Chloe's father, can report and take it back too, and Lisa's lesson says it was Tom" do
    travel_to t("2026-12-12 11:12")
    headers = tom_headers
    assert_equal "Daniel didn't show up?", screen(headers: headers)["title"]
    report(headers: headers)
    assert_response :ok
    assert_includes body.dig("lesson", "lines"), "You #{WAITING_LINE}"
    assert_includes lesson_screen["lines"], "Tom #{WAITING_LINE}"
    assert_equal "Daniel is here now", body.dig("take_back_no_show", "label")
    take_back(headers: headers)
    assert_response :ok
    assert_equal "withdrawn", lesson.no_show_report.status
  end

  test "a weather report waiting, or weather that stopped play, keeps a no-show from being reported; Daniel's no to the weather doesn't" do
    travel_to t("2026-12-12 11:05")
    Weather::StudentReport.new(users(:lisa), lesson, stopped_at: t("2026-12-12 11:00"), now: Time.current).call

    travel_to t("2026-12-12 11:12")
    assert_nil lesson_screen["report_no_show"]
    screen
    assert_equal NOT_REPORTABLE, [ response.status, *error ]
    report
    assert_equal NOT_REPORTABLE, [ response.status, *error ]

    Weather::AnswerStudentReport.new(lesson, agree: false, now: Time.current, by: users(:daniel)).call
    assert_equal path, lesson_screen.dig("report_no_show", "api_path")

    Weather::Report.new(coach_profiles(:daniel), lesson.reload, stopped_at: t("2026-12-12 11:10"), now: Time.current).call
    assert_nil lesson_screen["report_no_show"]
    report
    assert_equal NOT_REPORTABLE, [ response.status, *error ]
    assert_equal 0, NoShowReport.count
  end

  # Seen on the test site, 13 Dec 2026: the cancelled lesson said both "Nothing is charged" and "charged in full".
  test "after Daniel says no to the weather and then agrees he didn't show up, Lisa's lesson only says nothing is charged" do
    travel_to t("2026-12-12 10:00")
    Weather::StudentReport.new(users(:lisa), lesson, stopped_at: nil, now: Time.current).call
    Weather::AnswerStudentReport.new(lesson, agree: false, now: Time.current, by: users(:daniel)).call
    assert_includes lesson_screen["lines"], "Daniel said no to the weather report, so the lesson goes ahead as booked."

    travel_to t("2026-12-12 11:12")
    report
    travel_to t("2026-12-12 11:20")
    answer("agree")
    assert_equal "Cancelled", lesson_screen["status"]
    assert_equal [ "This lesson was cancelled because Daniel didn't show up. Nothing is charged. 1 credit refunded." ], body["lines"]
  end

  test "another family's lesson, a booking that became a group class, a coach's login and an id that is no lesson are not found; signed out is 401" do
    marcus = lessons(:marcus_today)
    travel_to marcus.starts_at + 15.minutes
    [ -> { screen(marcus) }, -> { report(marcus) }, -> { take_back(marcus) } ].each do |call|
      call.call
      assert_equal [ 404, "not_found" ], [ response.status, error.first ]
    end

    travel_to t("2026-12-12 11:12")
    [ :alex, :daniel ].each do |name|
      [ -> { screen(headers: auth(name)) }, -> { report(headers: auth(name)) }, -> { take_back(headers: auth(name)) } ].each do |call|
        call.call
        assert_equal [ 404, "not_found" ], [ response.status, error.first ], name
      end
    end
    get "/api/v1/student/lessons/#{SecureRandom.uuid}/no_show", headers: auth(:lisa)
    assert_response :not_found
    get path
    assert_response :unauthorized
    post path, as: :json
    assert_response :unauthorized
    post take_back_path, as: :json
    assert_response :unauthorized
    assert_equal 0, NoShowReport.count

    lesson.update_column(:status, "class_made")
    [ -> { screen }, -> { report }, -> { take_back } ].each do |call|
      call.call
      assert_equal [ 404, "not_found" ], [ response.status, error.first ]
    end
    assert_equal 0, NoShowReport.count
  end
end
