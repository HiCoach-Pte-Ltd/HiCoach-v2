require "test_helper"
require Rails.root.join("test/support/explore_world")

# The coach's screens that list group classes read everyone in them at once: a coach with many classes asks the
# database no more than one with a few. Sat 12 Dec 2026, 8:45 am.
class CoachClassQueriesTest < ActionDispatch::IntegrationTest
  include ExploreWorld

  def coach = coach_profiles(:new_coach)

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @auth = auth(:new_coach)
  end

  # Tomorrow's nth class, at a picked place, started by a student: one more is in it, one cancelled late and waits
  # for the coach's answer, one is in line and it is hidden from one. And the nth weekly class, with two in it who pay monthly.
  def classes(n)
    starter, member, late, waiting, hidden = Array.new(5) { |i| Learner.create!(name: "Child #{n}#{('A'..'E').to_a[i]}", birth_year: 2016) }
    one_off = make_class(coach, "Clinic #{n}", days: 1, capacity: 3, starts_at: (t("2026-12-13 08:00") + n.hours).iso8601,
                                               rates: [ 9000, 6000, 5000 ].each.with_index(1).map { |cents, students| { students: students, hourly_rate_cents: cents } })
    put_class_at(one_off, :kallang)
    one_off.update!(started_by: starter)
    Lesson.create!(coach_profile: coach, sport: one_off.sport, learner: starter, payer: users(:marcus), starts_at: one_off.starts_at, ends_at: one_off.ends_at,
                   status: "declined", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24, group_class: one_off,
                   court_booker: "student", student_note_for_coach: "Note #{n}")
    [ starter, member ].each { place(one_off, _1) }
    place(one_off, late).update!(status: "cancelled", cancelled_at: Time.current, late_charge_cents: 5000)
    GroupClassWait.create!(group_class: one_off, learner: waiting, payer: users(:lisa))
    GroupClassHiding.create!(group_class: one_off, learner: hidden)

    make_class(coach, "Weekly #{n}", repeats: true, starts_at: (t("2026-12-14 08:00") + n.hours).iso8601)
    week = coach.group_classes.where(title: "Weekly #{n}").order(:starts_at).first
    month = ClassMonth.create!(group_class_series: week.group_class_series, learner: member, payer: users(:marcus), month: "2026-12-01", status: "paid",
                               value_cents: 20_000, amount_cents: 20_000)
    ClassMonthShare.create!(class_month: month, group_class: week, cents: 5000, coach_cents: 4500)
    place(week, member)
    place(week, late).update_columns(monthly: true) # their month isn't paid for yet
  end

  def place(group_class, learner) = GroupClassPlace.create!(group_class: group_class, learner: learner, payer: users(:marcus))

  # Every query counts, also one the request answers from memory.
  def queries(path)
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get "/api/v1/coach/#{path}", headers: @auth }
    assert_response :success
    count
  end

  test "the classes, Home, Schedule and Requests ask for no more with five of each class than with two" do
    screens = %w[group_classes home schedule requests]
    (1..2).each { classes(_1) }
    screens.each { queries(_1) } # what is read once for the process is read here
    two = screens.index_with { queries(_1) }
    (3..5).each { classes(_1) }
    assert_equal two, screens.index_with { queries(_1) }

    get "/api/v1/coach/requests", headers: @auth
    assert_equal 5, response.parsed_body["late_class_cancels"].size
  end

  test "each class in the list says what it says on its own" do
    (1..2).each { classes(_1) }
    get "/api/v1/coach/group_classes", headers: @auth
    listed = response.parsed_body["group_classes"]
    clinic = listed.find { _1["title"] == "Clinic 2" }
    assert_equal [ [ "Child 2A", "Child 2B" ], [ "Child 2D" ], [ "Child 2E" ], [ "Child 2C" ] ],
                 clinic.values_at("students", "waiting_list").map { |who| who.map { _1["learner_name"] }.sort } + [ clinic["hidden_from"], clinic["late_cancels"].map { _1["learner_name"] } ]
    assert_includes clinic["lines"], "Child's note: Note 2"
    assert_equal 2, listed.count { _1["title"].start_with?("Clinic") }
    listed.each do |group_class|
      get "/api/v1/coach/group_classes/#{group_class['id']}", headers: @auth
      assert_equal group_class.except("calendar_file_url"), response.parsed_body["group_class"].except("calendar_file_url")
    end
  end
end
