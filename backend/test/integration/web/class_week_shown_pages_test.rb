require "test_helper"

# Pressing on a page of a weekly class is about the week it showed, whatever became of that week since: never the next one.
# The forms are sent as the page has them. Daniel's Clinic is every Wednesday at 8:00 am from 16 Dec 2026, S$60 each, and
# Chloe has a place every week.
class WebClassWeekShownPagesTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def weeks = @series.group_classes.order(:starts_at)
  def path = "/g/#{@series.display_code}"

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @first = GroupClasses::Create.new(coach, ActionController::Parameters.new(
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang", capacity: 4, title: "Clinic", repeats: true,
      rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } }
    ), now: Time.current).call
    @series = @first.group_class_series
  end

  def join = GroupClasses::Join.new(@first, lisa, now: Time.current, child_names: [ "Chloe" ]).call
  def sign_in = post("/auth/password", params: { email: lisa.email, password: "correct-horse" })

  # The page's own form for that action, as [address, what it sends].
  def form(page, action)
    get page
    form = css_select("form[action$='/#{action}']").first
    [ form["action"], form.css("input[type=hidden]").to_h { [ _1["name"], _1["value"] ] } ]
  end

  def press((address, sent), **more)
    post address, params: sent.merge(more.stringify_keys)
    follow_redirect! while response.redirect?
    css_select("[role=status], [role=alert]").map { _1.text.squish }.join(" ")
  end

  # The weeks Chloe still has a place in, by the day of the month.
  def places = GroupClassPlace.confirmed.where(learner: chloe, group_class: weeks).map { _1.group_class.starts_at.in_time_zone.day }.sort

  test "pressing twice gives up only the week that was shown" do
    join
    sign_in
    pop_up = form("#{path}?week=2026-12-23", "leave")
    assert_includes css_select("#leave-#{chloe.id}").text, "Just this class is Wed 23 Dec, 8:00 am."
    assert_includes press(pop_up, scope: "this_class"), "The place on Wed 23 Dec is cancelled."
    assert_equal 1, css_select("main").text.scan("Daniel has been told.").size
    assert_equal [ 6, 16, 30 ], places
    assert_no_difference("Notification.count") do
      assert_includes press(pop_up, scope: "this_class"), "The place on Wed 23 Dec is cancelled already."
    end
    assert_equal [ 6, 16, 30 ], places
  end

  test "a week the other parent gave up meanwhile is cancelled already, and nothing else is given up" do
    join
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: %w[parent])
    [ lisa, tom ].each { GuardianLink.find_or_create_by!(parent: _1, learner: chloe) }
    sign_in
    pop_up = form("#{path}?week=2026-12-23", "leave")
    GroupClasses::Leave.new(weeks.second, tom, learner_id: chloe.id, scope: "this_class", now: Time.current).call
    assert_includes press(pop_up, scope: "this_class"), "The place on Wed 23 Dec is cancelled already."
    assert_equal [ 6, 16, 30 ], places
  end

  test "a late one is charged once, and pressed again says what it cost" do
    give_card(lisa)
    with_payments do
      join
      travel_to t("2026-12-15 20:00")
      sign_in
      pop_up = form(path, "leave")
      assert_includes css_select("#leave-#{chloe.id}").text, "so you pay S$60 for the place on Wed 16 Dec."
      cost = "Chloe cancelled Wed 16 Dec after free cancellation ended, so you pay S$60 for the place."
      press(pop_up, scope: "this_class")
      assert_includes css_select("main").text.squish, cost
      assert_includes press(pop_up, scope: "this_class"), "The place on Wed 16 Dec is cancelled already."
      assert_includes css_select("main").text.squish, cost
      assert_equal [ [ @first.id, 6000 ] ], GroupClassPlace.late.pluck(:group_class_id, :late_charge_cents)

      # Once another week is what the link opens, the answer itself says it.
      travel_to t("2026-12-16 09:30")
      assert_match(/\AThe place on Wed 16 Dec is cancelled already\. .*S\$60/, press(pop_up, scope: "this_class"))
      assert_equal [ 6, 23, 30 ], places
    end
  end

  test "a class that has begun since the page was opened is refused, and no other week is given up" do
    join
    travel_to t("2026-12-16 07:50")
    sign_in
    pop_up = form(path, "leave")
    travel_to t("2026-12-16 09:30")
    %w[this_class every_week].each do |scope|
      assert_includes press(pop_up, scope: scope), Copy.refusal("class_started")
    end
    assert_equal [ 6, 16, 23, 30 ], places
  end

  test "a page that doesn't say which class it showed is refused" do
    join
    sign_in
    address, sent = form(path, "leave")
    other = GroupClasses::Create.new(coach, ActionController::Parameters.new(
      starts_at: "2026-12-18T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang", capacity: 4, repeats: true,
      rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } }
    ), now: Time.current).call
    [ sent.except("class_id"), sent.merge("class_id" => "nonsense"), sent.merge("class_id" => other.id) ].each do |old|
      assert_includes press([ address, old.merge("week" => "2026-12-23") ], scope: "this_class"), Copy.refusal("class_page_old")
    end
    assert_equal [ 6, 16, 23, 30 ], places
  end

  test "one that became late since the page was opened is not cancelled before its cost is shown" do
    give_card(lisa)
    with_payments do
      join
      travel_to t("2026-12-15 07:50")
      sign_in
      pop_up = form(path, "leave")
      travel_to t("2026-12-15 08:10")
      %w[this_class every_week].each { assert_includes press(pop_up, scope: _1), Copy.refusal("cancel_cost_changed") }
      assert_equal [ 6, 16, 23, 30 ], places
      assert_includes css_select("#leave-#{chloe.id}").text, "so you pay S$60 for the place on Wed 16 Dec."
      assert_includes press(form(path, "leave"), scope: "this_class"), "The place on Wed 16 Dec is cancelled."
      assert_equal [ 6000 ], GroupClassPlace.late.pluck(:late_charge_cents)
    end
  end

  test "the waiting list joined, and left, is the one of the week that was shown" do
    @first.update!(capacity: 2)
    @series.update!(capacity: 2)
    weeks.update_all(capacity: 2)
    %i[marcus priya].each { GroupClasses::Join.new(@first, users(_1), now: Time.current, myself: true).call }
    sign_in
    joining = form(path, "wait")
    press(joining, way: "tell", myself: "1")
    assert_equal [ @first.id ], GroupClassWait.waiting.pluck(:group_class_id)
    leaving = form(path, "stop_waiting")

    # The week after is what the link opens now, with a list of its own.
    travel_to t("2026-12-16 09:30")
    sign_in
    assert_includes press(joining, way: "tell", myself: "1"), Copy.refusal("class_closed")
    assert_equal [ @first.id ], GroupClassWait.pluck(:group_class_id)
    press(form(path, "wait"), way: "tell", myself: "1")
    press(leaving)
    assert_equal [ weeks.second.id ], GroupClassWait.waiting.pluck(:group_class_id)
  end
end
