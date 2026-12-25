require "test_helper"

# A group class opened in the app by its link, hicoach.app/g/CODE (spec, "Deep links"): the class page for whoever has
# the link, as hicoach.app shows it, and joining from it. Sat 12 Dec 2026, 8:45 am. Daniel's Beginners' clinic is on
# Wed 16 Dec at 8:00 am, for up to 4.
class StudentGroupClassLinkTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  setup do
    travel_to t("2026-12-12 08:45")
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: chloe, joined_on: Date.new(2026, 9, 1))
  end

  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
  end

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def path(id, action = nil) = [ "/api/v1/student/group_classes/#{id}", action ].compact.join("/")
  def body = response.parsed_body
  def error = body["error"]

  test "Marcus, who isn't in the class, opens its link and joins from it; the class is then his by its id" do
    group_class = make_class
    get path(group_class.shared_code), headers: auth(:marcus)
    assert_response :ok
    assert_equal [ group_class.id, "open", "Beginners' clinic with Daniel Reyes", nil ], body.values_at("id", "state", "title", "invite")
    assert_equal [ "Join the class", "Message Daniel", "Daniel's page" ], body["buttons"].values_at("join", "message", "coach_page")
    assert_equal [ [], [], [] ], body.values_at("learners", "waits", "approvals")
    join = body.dig("join", "api_path")
    assert_equal path(group_class.shared_code, "join"), join

    2.times do
      post join, params: { myself: true }, headers: auth(:marcus), as: :json
      assert_response :ok
      assert_equal [ "joined", path(group_class.id, "join") ], [ body.dig("group_class", "state"), body.dig("group_class", "join", "api_path") ]
    end
    assert_equal 1, group_class.reload.joined
    get path(group_class.id), headers: auth(:marcus)
    assert_response :ok
  end

  test "the code is read as hicoach.app reads it, and signed out is refused" do
    code = make_class.shared_code
    get path(code.downcase.delete("-")), headers: auth(:marcus)
    assert_response :ok
    get path(code)
    assert_response :unauthorized
    get path("AAAAA-AAAAA"), headers: auth(:marcus)
    assert_response :not_found
  end

  test "a full class: Marcus joins its waiting list from the link" do
    group_class = make_class(capacity: 2)
    [ users(:priya), lisa ].each { GroupClasses::Join.new(group_class, _1, now: Time.current, myself: true).call }
    get path(group_class.shared_code), headers: auth(:marcus)
    assert_equal [ "full", path(group_class.shared_code, "wait") ], [ body["state"], body.dig("wait", "api_path") ]
    post body.dig("wait", "api_path"), params: { myself: true, way: "tell" }, headers: auth(:marcus), as: :json
    assert_response :ok
    assert_equal "waiting", body.dig("group_class", "state")
  end

  test "a class Daniel hid from Chloe says only that it is no longer available, by its link as by its page" do
    group_class = make_class
    GroupClasses::Hiding.new(group_class, now: Time.current).save([ chloe.id ])
    get path(group_class.shared_code), headers: auth(:lisa)
    assert_response :not_found
    assert_equal "This class is no longer available.", error["message"]
    post path(group_class.shared_code, "join"), params: { myself: true }, headers: auth(:lisa), as: :json
    assert_response :not_found
    assert_equal 0, group_class.reload.joined
  end

  test "Daniel opens his own link: his class, with nobody to message" do
    get path(make_class.shared_code), headers: auth(:daniel)
    assert_response :ok
    assert_equal [ nil, nil ], body["buttons"].fetch_values("message", "coach_page")
  end

  test "a class whose time was taken names Daniel's booking page" do
    group_class = make_class
    group_class.update!(status: "taken")
    get path(group_class.shared_code), headers: auth(:marcus)
    assert_equal [ "taken", "Go to Daniel's booking page" ], [ body["state"], body.dig("buttons", "booking_page") ]
    assert_nil body["buttons"].fetch("coach_page"), "the button above goes there already"
  end

  test "a weekly class's link opens its next class, and another week only for a family with a place in it" do
    first = make_class(repeats: true)
    series = first.group_class_series
    later = series.group_classes.order(:starts_at).second
    GroupClasses::Join.new(first, lisa, now: Time.current, child_names: [ "Chloe" ]).call
    get path(series.display_code), params: { week: "2026-12-23" }, headers: auth(:lisa)
    assert_equal later.id, body["id"]
    [ [ :marcus, "2026-12-23" ], [ :lisa, nil ], [ :lisa, "nonsense" ], [ :lisa, "9" * 200 ], [ :lisa, "2026-12-24" ] ].each do |who, week|
      get path(series.display_code), params: { week: week }.compact, headers: auth(who)
      assert_equal first.id, body["id"], "#{who} #{week}"
    end
  end
end
