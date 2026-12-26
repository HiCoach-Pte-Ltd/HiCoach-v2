require "test_helper"
require_relative "admin/admin_test_helper"

# A student reports rain in a group class through every door: hicoach.app, the app, the coach's app and the admin
# panel. Daniel's 1-hour class is on Wed 16 Dec at 8:00 am at S$50 each; Lisa has a place in it for her daughter
# Chloe, and Marcus has one.
class ClassWeatherTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def body = response.parsed_body
  def place = @class.places.find_by!(learner: chloe)
  def api = "/api/v1/student/group_classes/#{@class.id}/weather"
  def answer_path(answer) = "/api/v1/coach/group_classes/#{@class.id}/student_weather/#{place.id}/#{answer}"
  def page = "/home/classes/#{place.id}/weather"

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(weather_step_minutes: 15)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 1, title: "Beginners' clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 5000 } } }
    @class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
    GroupClasses::Join.new(@class, lisa, now: Time.current, child_names: [ "Chloe" ]).call
    GroupClasses::Join.new(@class, users(:marcus), now: Time.current, myself: true).call
    travel_to t("2026-12-16 08:32")
  end

  def sign_in_on_the_web(user)
    users(user).update!(password: "correct-horse") if users(user).encrypted_password.blank?
    post "/auth/password", params: { email: users(user).email, password: "correct-horse", return_to: "/home" }
  end

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def report = Weather::StudentReport.new(lisa, place, stopped_at: t("2026-12-16 08:30"), now: Time.current).call

  test "on hicoach.app Lisa picks when it stopped, and everyone in the class reads that it waits" do
    sign_in_on_the_web(:lisa)
    get "/g/#{@class.display_code}"
    assert_includes response.body, %(href="#{page}">Report weather)
    get page
    assert_response :ok
    [ "When did weather stop play?", "If Daniel agrees, it counts for everyone in the class: each student pays only for the time played.",
      "30 min counts as played", "Back to the class" ].each { assert_includes response.body, _1 }
    assert_not_includes response.body, "credit"

    post page, params: { stopped_at: "2026-12-16T08:31:00+08:00" }
    assert_redirected_to page
    post page, params: { stopped_at: "2026-12-16T08:30:00+08:00" }
    assert_redirected_to "/g/#{@class.shared_code}"
    assert_same_page_when_pressed_again { post page, params: { stopped_at: "2026-12-16T08:30:00+08:00" } }
    [ "Daniel has your weather report.", "You reported that weather stopped play at 8:30 am. Daniel can agree or say no until 10:00 am." ].each { assert_includes response.body, _1 }
    assert_not_includes response.body, page

    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:marcus)
    assert_nil body["report_weather"]
    assert_includes body["lines"], "Another student reported that weather stopped play at 8:30 am. Daniel can agree or say no until 10:00 am. " \
                                   "If Daniel doesn't answer by then, the report is accepted."
  end

  test "a coach who counts the whole class as played: the page says so, and no time is said to count" do
    @class.update!(weather_step_minutes: WeatherReport::WHOLE_LESSON)
    get api, params: { learner_id: chloe.id }, headers: auth(:lisa)
    assert_equal "Daniel counts the whole class as played when weather stops it, so the price stays the same.", body["intro_lines"].first
    assert_not_empty body["choices"]
    assert_no_match(/counts as played/, body["choices"].to_json)
  end

  test "before the class it asks Daniel to cancel it" do
    travel_to t("2026-12-16 07:00")
    get api, params: { learner_id: chloe.id }, headers: auth(:lisa)
    assert_equal [ true, [], "Ask to cancel", "If Daniel agrees before the class starts, it is cancelled for everyone and nobody is charged for it." ],
                 [ *body.values_at("before_start", "choices", "button"), body["intro_lines"].first ]
    assert_includes body["intro_lines"], "Daniel can agree or say no until 10:00 am. If Daniel doesn't answer by then, HiCoach asks, and nobody is charged until Daniel answers."
    post api, params: { learner_id: chloe.id }, headers: auth(:lisa), as: :json
    assert_response :ok
    assert_same_when_sent_again
    assert_includes Notification.find_by!(user: users(:daniel), kind: "student_weather_reported").body,
                    "Lisa asks you to cancel Beginners' clinic on Wed 16 Dec, 8:00 am for the weather."
    get "/api/v1/coach/requests", headers: auth(:daniel)
    assert_equal [ "Lisa asks you to cancel the class for the weather. If you agree before it starts, it is cancelled and nobody is charged for it.",
                   "Answer by 10:00 am. If you don't, HiCoach asks you, and nobody is charged until you answer." ],
                 body["class_weather_reports"].sole.values_at("line", "answer_by_line")
    post answer_path("agree"), headers: auth(:daniel), as: :json
    assert_equal "cancelled", body.dig("group_class", "status")
  end

  test "Daniel never answers a report made before the class: everyone reads that HiCoach asks, and staff mark what he says" do
    travel_to t("2026-12-16 07:00")
    Weather::StudentReport.new(lisa, place, stopped_at: nil, now: Time.current).call
    travel_to t("2026-12-16 10:01")
    LapseRequestsJob.perform_now
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:marcus)
    assert_includes body["lines"], "Another student asked Daniel to cancel the class for the weather. Daniel hasn't answered, so HiCoach is asking. Nobody is charged until then."
    get "/api/v1/coach/requests", headers: auth(:daniel)
    assert_equal "HiCoach is asking you about it. Nobody is charged until you answer.", body["class_weather_reports"].sole["answer_by_line"]

    sign_in_staff
    get admin_disagreements_path
    assert_select "nav a", text: "Disagreements (1)"
    assert_emails(1) { perform_enqueued_jobs { StaffWorkJob.perform_now } }
    assert_includes ActionMailer::Base.deliveries.last.text_part.decoded, "1 student asked to cancel a class for the weather, and the coach never answered: ask the coach. Open the list: #{WebAddress.base}/admin/disagreements"
    assert_select "#ask", text: "Ask the coach: did the weather stop this class?"
    assert_select "form[action=?]", admin_class_weather_answers_path, count: 0
    post admin_class_weather_answers_path, params: { place_id: place.id, rained: "no" }
    assert_equal "waiting", place.student_weather_report.reload.status

    sign_in_approver
    get admin_disagreements_path
    assert_select "form[action=?]", admin_class_weather_answers_path, count: 2
    css_select("form[action='#{admin_class_weather_answers_path}']").pluck("data-ask").each do |question|
      assert_match(/\ADaniel Reyes says .*the class on Wed 16 Dec 2026, 8:00 am .* It can't be undone\.\z/, question)
    end
    post admin_class_weather_answers_path, params: { place_id: place.id, rained: "no" }
    follow_redirect!
    assert_select ".admin-flash", text: /is marked as played\. Its students are charged within 5 minutes\./
    assert_select "#ask", count: 0
    assert_equal "declined", place.student_weather_report.reload.status
  end

  test "in the app Lisa reports it, and Daniel's yes from his requests stops the class for everybody" do
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:lisa)
    assert_equal({ "learner_id" => chloe.id, "label" => "Report weather", "api_path" => api }, body["report_weather"])
    get api, params: { learner_id: chloe.id }, headers: auth(:lisa)
    assert_matches_example "student_class_weather.json", body
    post api, params: { learner_id: chloe.id, stopped_at: "2026-12-16T08:30:00+08:00" }, headers: auth(:lisa), as: :json
    assert_equal "Daniel has your weather report. You'll be told when Daniel answers.", body["notice"]

    get "/api/v1/coach/requests", headers: auth(:daniel)
    asked = body["class_weather_reports"].sole
    assert_equal [ place.id, @class.id, "Chloe", "2026-12-16T10:00:00+08:00", "Answer by 10:00 am. If you don't, it is accepted." ],
                 [ asked["id"], asked.dig("group_class", "id"), *asked.values_at("learner_name", "answer_by", "answer_by_line") ]
    assert_match(/\ALisa reported that weather stopped play at 8:30 am. If you agree, it counts for the whole class. 30 min counts as played. Each student pays S\$25 instead of S\$50./, asked["line"])
    get "/api/v1/coach/group_classes/#{@class.id}", headers: auth(:daniel)
    assert_equal [ place.id, asked["line"], false ], [ *body.dig("group_class", "student_weather").values_at("id", "line"), body.dig("group_class", "can_report_weather") ]

    post answer_path("agree"), headers: auth(:daniel), as: :json
    assert_equal [ nil, "Weather stopped the class at 8:30 am. 30 min counts as played, so each student pays S$25." ],
                 body["group_class"].values_at("student_weather", "weather_line")
    assert_same_when_sent_again
    post answer_path("decline"), headers: auth(:daniel), as: :json
    assert_equal [ 409, "not_waiting" ], [ response.status, body.dig("error", "code") ]
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:marcus)
    assert_includes body["lines"], "Weather stopped the class at 8:30 am. 30 min counts as played, so you pay S$25."
  end

  test "said no: Lisa reads it, and Marcus can still report" do
    report
    post answer_path("decline"), headers: auth(:daniel), as: :json
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:lisa)
    assert_includes body["lines"], "Daniel said no to the weather report, so the class is charged in full. If that's not right, write to hello@hicoach.app."
    assert_nil body["report_weather"]
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:marcus)
    assert_equal "Report weather", body.dig("report_weather", "label")
  end

  test "another family's place, another coach and one too early are turned away" do
    sign_in_on_the_web(:marcus)
    get page
    assert_response :not_found
    get api, params: { learner_id: chloe.id }, headers: auth(:marcus)
    assert_response :not_found
    travel_to t("2026-12-16 06:29")
    post api, params: { learner_id: chloe.id }, headers: auth(:lisa), as: :json
    assert_equal [ "not_reportable", "Weather can be reported once for a class, from 1.5 hours before it starts until it ends." ],
                 body["error"].values_at("code", "message")
    travel_to t("2026-12-16 08:32")
    report
    post answer_path("agree"), headers: auth(:other_coach), as: :json
    assert_response :not_found
    assert_equal "waiting", place.student_weather_report.status
  end

  test "Daniel is reminded while it waits, and staff see the report and its answer" do
    report
    thing = Reminders::Waiting.new(now: Time.current).things.find { _1.kind == "weather" && _1.record == place.student_weather_report }
    assert_equal [ users(:daniel).id, "weather report for Beginners' clinic on Wed 16 Dec, 8:00 am" ], [ thing.user_id, Reminders::Words.label(thing, users(:daniel)) ]
    Weather::AnswerStudentReport.new(place, agree: false, now: Time.current, by: users(:daniel)).call
    sign_in_staff
    get admin_group_class_path(@class)
    assert_includes response.body, "Weather, reported by Lisa Moh for Chloe&#39;s place"
    assert_includes response.body, "Stopped at 8:30 am, the coach said no"
  end

  test "with no phone that gets notices, the page says where the answer shows, as after a no-show report" do
    sign_in_on_the_web(:lisa)
    post page, params: { stopped_at: "2026-12-16T08:30:00+08:00" }
    assert_equal "Daniel has your weather report. Daniel's answer shows here. To be told at once, get the HiCoach app.", flash[:notice]
  end

  test "on hicoach.app a time not offered goes back to the times with the reason, and a report after the class to the class" do
    sign_in_on_the_web(:lisa)
    post page, params: { stopped_at: "2026-12-16T08:31:00+08:00" }
    follow_redirect!
    assert_select ".web-error", "Weather can't be reported at that time. Pick one of the times shown."
    assert_select "input[name=stopped_at]"
    travel_to t("2026-12-16 12:00")
    post page, params: { stopped_at: "2026-12-16T08:30:00+08:00" }
    follow_redirect!
    assert_select ".web-error", Copy.refusal("student_class_not_reportable")
    assert_nil place.student_weather_report
  end

  test "a place of a paid month says that the month isn't refunded for weather" do
    says = "A paid month isn't refunded for weather."
    sign_in_on_the_web(:lisa)
    get page
    assert_not_includes css_select(".web-lines").text, says
    place.update_columns(monthly: true)
    get page
    assert_includes css_select(".web-lines").text, says
  end
end
