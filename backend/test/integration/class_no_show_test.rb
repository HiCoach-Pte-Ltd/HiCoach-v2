require "test_helper"
require_relative "admin/admin_test_helper"

# A student in a group class reports that the coach didn't show up, through every door: hicoach.app, the app, the
# coach's app and the admin panel. Daniel's 1-hour class is on Wed 16 Dec at 8:00 am; Lisa has a place in it for her
# daughter Chloe, and Marcus has one. One accepted report means that nobody pays for the class (NoShows).
class ClassNoShowTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def body = response.parsed_body
  def place = @class.places.find_by!(learner: chloe)
  def api(action = nil) = [ "/api/v1/student/group_classes/#{@class.id}/no_show", action ].compact.join("/")
  def page = "/home/classes/#{place.id}/no-show"
  LINK = "My coach didn&#39;t show up".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @class = make_class
    travel_to t("2026-12-16 08:12")
  end

  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 1, title: "Beginners' clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 5000 } } }.merge(overrides)
    made = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
    GroupClasses::Join.new(made, lisa, now: Time.current, child_names: [ "Chloe" ]).call
    GroupClasses::Join.new(made, users(:marcus), now: Time.current, myself: true).call
    made
  end

  def sign_in_on_the_web(user)
    users(user).update!(password: "correct-horse") if users(user).encrypted_password.blank?
    post "/auth/password", params: { email: users(user).email, password: "correct-horse", return_to: "/home" }
  end
  def report = NoShows::Report.new(lisa, place, now: Time.current).call

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  test "on hicoach.app Lisa reads what happens, reports it, and takes it back when Daniel comes" do
    sign_in_on_the_web(:lisa)
    get "/g/#{@class.display_code}"
    assert_includes response.body, %(href="#{page}">#{LINK})
    get page
    assert_response :ok
    [ "Daniel didn&#39;t show up?", "Beginners&#39; clinic with Daniel, Wed 16 Dec, 8:00 am", "If Daniel agrees or doesn&#39;t answer, nothing is charged for Chloe&#39;s place, and nobody else in the class pays either.",
      "If Daniel says the class went ahead, Chloe&#39;s place is charged in full.", "Back to the class" ].each { assert_includes response.body, _1 }

    post page
    assert_redirected_to "/g/#{@class.shared_code}"
    follow_redirect!
    [ "Daniel has your report.", "You reported that Daniel didn&#39;t show up for Chloe. Daniel can answer until midnight. " \
                                 "If Daniel doesn&#39;t, nobody pays for this class.", "Daniel is here now" ].each { assert_includes response.body, _1 }
    post "#{page}/take_back"
    follow_redirect!
    assert_includes response.body, "The report is taken back. The place stays as booked."
    assert_equal "withdrawn", place.no_show_report.status
  end

  test "a class that ends near midnight can be reported, on hicoach.app and in the app" do
    @class.update!(starts_at: t("2026-12-16 22:30"), ends_at: t("2026-12-16 23:30"))
    travel_to t("2026-12-16 22:45")
    sign_in_on_the_web(:lisa)
    get page
    assert_response :ok
    assert_includes response.body, "can answer until Thu 17 Dec, 12:30 am."
    get "#{api}?learner_id=#{chloe.id}", headers: auth(:lisa)
    assert_response :ok
    assert_includes response.body, "can answer until Thu 17 Dec, 12:30 am."
  end

  test "alone in the class, Lisa reads nothing about anybody else" do
    @class.places.find_by!(payer: users(:marcus)).update!(status: "cancelled", cancelled_at: t("2026-12-13 08:00"))
    sign_in_on_the_web(:lisa)
    get page
    assert_includes response.body, "nothing is charged for Chloe&#39;s place."
    assert_not_includes response.body, "nobody else"
  end

  test "a weekly class that is on opens its own week, and the report goes back to it" do
    travel_to(t("2026-12-12 08:45")) { @class = make_class(starts_at: "2026-12-17T08:00:00+08:00", repeats: true) }
    travel_to t("2026-12-17 08:12")
    sign_in_on_the_web(:lisa)
    week = "/g/#{@class.shared_code}?week=2026-12-17"
    get "/home"
    assert_includes response.body, week
    get week
    assert_includes response.body, page
    post page
    assert_redirected_to week
  end

  test "another family's place, one given up and one too early are turned away" do
    sign_in_on_the_web(:marcus)
    get page
    assert_response :not_found
    get api, params: { learner_id: chloe.id }, headers: auth(:marcus)
    assert_response :not_found

    travel_to t("2026-12-16 08:09")
    sign_in_on_the_web(:lisa)
    get page
    assert_redirected_to "/g/#{@class.shared_code}"
    post api, params: { learner_id: chloe.id }, headers: auth(:lisa), as: :json
    assert_equal [ "not_reportable", "You can report once for each place that your coach didn't show up, from 10 minutes into the class until it ends." ],
                 body["error"].values_at("code", "message")
    place.update_columns(status: "cancelled", cancelled_at: Time.current)
    post api, params: { learner_id: chloe.id }, headers: auth(:lisa), as: :json
    assert_response :not_found
  end

  test "one home's IPv6 addresses count as one, as on every page" do
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      Web::BaseController::REQUESTS_A_MINUTE.times { get page, env: { "REMOTE_ADDR" => "2001:db8:1:1::#{(_1 + 1).to_s(16)}" } }
      get page, env: { "REMOTE_ADDR" => "2001:db8:1:1::ffff" }
      assert_response :too_many_requests
    end
  end

  test "in the app Lisa reports it, and Daniel agrees from his requests" do
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:lisa)
    assert_equal [ { "learner_id" => chloe.id, "label" => "My coach didn't show up", "api_path" => api } ], body["report_no_show"]
    get api, params: { learner_id: chloe.id }, headers: auth(:lisa)
    assert_matches_example "student_class_no_show.json", body
    post api, params: { learner_id: chloe.id }, headers: auth(:lisa), as: :json
    assert_equal "Daniel has your report. You'll be told when Daniel answers.", body["notice"]
    assert_equal [ [], [ { "learner_id" => chloe.id, "label" => "Daniel is here now", "api_path" => api("take_back") } ] ],
                 body["group_class"].values_at("report_no_show", "take_back_no_show")
    assert_same_when_sent_again

    get "/api/v1/coach/requests", headers: auth(:daniel)
    asked = body["class_no_show_reports"].sole
    assert_equal [ place.id, @class.id, "Chloe", "2026-12-17T00:00:00+08:00" ], [ asked["id"], asked.dig("group_class", "id"), *asked.values_at("learner_name", "answer_by") ]
    assert_match(/\ALisa reported at 8:12 am that you didn't show up/, asked["line"])
    post "/api/v1/coach/group_classes/#{@class.id}/no_show_reports/#{place.id}/agree", headers: auth(:daniel), as: :json
    assert_response :ok
    assert_equal [ [ "Chloe", nil ] ], body.dig("group_class", "no_show_reports").map { _1.values_at("learner_name", "answer_by_line") }
    assert_same_when_sent_again
    post "/api/v1/coach/group_classes/#{@class.id}/no_show_reports/#{place.id}/decline", headers: auth(:daniel), as: :json
    assert_equal [ 409, "not_waiting" ], [ response.status, body.dig("error", "code") ]

    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:lisa)
    assert_equal [ "Daniel didn't show up", [ "Beginners' clinic with Daniel Reyes.", "Daniel didn't show up for Chloe, so nothing is charged for Chloe's place." ] ],
                 body.values_at("title", "lines")
    # Marcus reported nothing, and reads the same.
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:marcus)
    assert_equal [ "Daniel didn't show up", [ "Beginners' clinic with Daniel Reyes.", "Daniel didn't show up, so nothing is charged for your place." ], [] ],
                 body.values_at("title", "lines", "report_no_show")
    get "/api/v1/student/home", headers: auth(:lisa)
    assert_not_includes response.body, @class.id
  end

  test "said no: Lisa reads that the place is charged, and what she can do" do
    report
    post "/api/v1/coach/group_classes/#{@class.id}/no_show_reports/#{place.id}/decline", headers: auth(:daniel), as: :json
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:lisa)
    assert_includes body["lines"], "Daniel says the class went ahead, so Chloe's place is charged in full, unless another report is still open. If you disagree, you can report it for 48 hours after the class."
  end

  test "another coach can't answer it, and the coach is reminded while it waits" do
    report
    post "/api/v1/coach/group_classes/#{@class.id}/no_show_reports/#{place.id}/agree", headers: auth(:other_coach), as: :json
    assert_response :not_found
    thing = Reminders::Waiting.new(now: Time.current).things.find { _1.kind == "no_show" }
    assert_equal [ users(:daniel).id, "no-show report for Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am" ], [ thing.user_id, Reminders::Words.label(thing, users(:daniel)) ]
  end

  test "staff see the report and its answer on the class's page" do
    report
    NoShows::Answer.new(place, agree: false, now: Time.current, by: users(:daniel)).call
    sign_in_staff
    get admin_group_class_path(@class)
    assert_includes response.body, "Coach didn&#39;t show up, reported by Lisa Moh for Chloe&#39;s place"
    assert_includes response.body, "The coach said no"
  end

  test "on hicoach.app: with a phone she is told, pressed twice it is one report, and one that comes too late says why" do
    give_phone(lisa)
    sign_in_on_the_web(:lisa)
    assert_same_page_when_pressed_again { post page }
    follow_redirect! if response.redirect?
    assert_includes response.body, "Daniel has your report. You&#39;ll be told when Daniel answers."

    NoShows::Answer.new(place, agree: false, now: Time.current, by: users(:daniel)).call
    post "#{page}/take_back"
    follow_redirect!
    assert_select ".web-error", 1
    assert_not_includes response.body, Student::ClassNoShowPage::TAKEN_BACK_NOTICE
    assert_equal "declined", place.reload.no_show_report.status

    place.no_show_report.destroy!
    travel_to t("2026-12-16 09:01")
    post page
    follow_redirect!
    assert_select ".web-error", /You can report once for each place/
    assert_nil NoShowReport.find_by(group_class_place: place)
  end
end
