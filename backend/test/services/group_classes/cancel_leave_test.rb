require "test_helper"

# Leaving and cancelling a group class (spec, "Leaving and cancelling a class", 8 Dec 2026): a
# student gives up a place, the coach cancels a class, a holiday cancels the classes in it, and the
# 8 pm check cancels a class with too few students.
class GroupClasses::CancelLeaveTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def marcus = learners(:marcus)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  # A 90-minute class on Wed 16 Dec at 8:00 am, for up to 4, needing 2.
  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 1, hourly_rate_cents: 10_000 }, { students: 2, hourly_rate_cents: 6000 },
                        { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
  end

  def join(group_class, user, at: now) = GroupClasses::Join.new(group_class, users(user), now: at, myself: true).call

  def leave(group_class, user, learner, scope: "this_class", at: now)
    GroupClasses::Leave.new(group_class, users(user), learner_id: learner.id, scope: scope, now: at).call
  end

  def cancel(group_class, scope: "this_class", at: now) = GroupClasses::Cancel.new(coach, group_class, scope: scope, now: at).call

  def held?(from, to) = Requests::TimeCheck.class_at?(coach, t(from), t(to))

  def refusal
    yield
    nil
  rescue Requests::Refused => e
    [ e.code, e.http_status ]
  end

  def statuses(series) = series.group_classes.order(:starts_at).pluck(:status)

  def places_of(learner, series) = GroupClassPlace.confirmed.where(group_class: series.group_classes, learner: learner).count

  def page(group_class, user) = GroupClasses::Page.new(group_class.reload, user && users(user), now: now)

  test "a student leaves a class before it starts: the place goes, Daniel is told, and they can join again" do
    group_class = make_class
    join(group_class, :marcus)
    join(group_class, :priya)

    places = leave(group_class, :marcus, marcus)
    assert_equal [ [ "cancelled", now ] ], places.map { [ _1.status, _1.cancelled_at ] }
    assert_equal 1, group_class.joined
    told = Notification.where(user: users(:daniel), kind: "class_left").sole.data
    assert_equal [ "Marcus Tan", "Marcus Tan", false, 1, 4, "Beginners' clinic" ],
                 told.values_at("learner_name", "payer_name", "every_week", "joined", "capacity", "title")
    assert held?("2026-12-16 08:00", "2026-12-16 09:30"), "Priya is still in it"

    leave(group_class, :priya, learners(:priya))
    assert_not held?("2026-12-16 08:00", "2026-12-16 09:30"), "a one-off class with nobody in it holds nothing"

    join(group_class, :marcus)
    assert_equal 1, group_class.joined
  end

  test "leaving is refused for a place that isn't yours, once the class has started, and for a scope that doesn't fit" do
    group_class = make_class
    join(group_class, :marcus)
    assert_equal [ "class_no_place", 409 ], refusal { leave(group_class, :priya, learners(:priya)) }
    assert_equal [ "class_no_place", 409 ], refusal { leave(group_class, :priya, marcus) }
    assert_equal [ "class_scope", 422 ], refusal { leave(group_class, :marcus, marcus, scope: "every_week") }
    assert_equal [ "class_scope", 422 ], refusal { leave(group_class, :marcus, marcus, scope: "forever") }
    assert_equal [ "class_started", 409 ], refusal { leave(group_class, :marcus, marcus, at: t("2026-12-16 08:00")) }
    assert_equal 1, group_class.joined
  end

  test "leaving just this class of a weekly class keeps the place in every other week" do
    first = make_class(repeats: true)
    series = first.group_class_series
    join(first, :marcus)
    assert_equal 4, places_of(marcus, series)

    leave(first, :marcus, marcus)
    assert_equal [ 0, 3 ], [ first.joined, places_of(marcus, series) ]
    assert series.members.confirmed.exists?(learner: marcus)

    travel_to(t("2026-12-20 03:23")) { ExtendWeeklyClassesJob.perform_now }
    assert_equal [ marcus.id ], series.group_classes.find_by!(starts_at: t("2027-01-13 08:00")).places.confirmed.pluck(:learner_id)
  end

  test "leaving the entire series gives up every week still to come, and later weeks are made without them" do
    first = make_class(repeats: true)
    series = first.group_class_series
    join(first, :marcus)
    leave(first, :marcus, marcus)                         # this week first
    leave(first, :marcus, marcus, scope: "every_week")    # then the rest, from the same page

    assert_equal 0, places_of(marcus, series)
    assert_equal [ "cancelled", now ], series.members.find_by!(learner: marcus).then { [ _1.status, _1.cancelled_at ] }
    assert_equal [ false, true ], Notification.where(user: users(:daniel), kind: "class_left").order(:created_at).map { _1.data["every_week"] }
    assert_equal [ "class_no_place", 409 ], refusal { leave(first, :marcus, marcus, scope: "every_week") }

    travel_to(t("2026-12-20 03:23")) { ExtendWeeklyClassesJob.perform_now }
    assert_empty series.group_classes.find_by!(starts_at: t("2027-01-13 08:00")).places
  end

  test "the coach cancels a class: its students are told once, nobody is in an open class, and the time is free" do
    group_class = make_class
    join(group_class, :marcus)
    join(group_class, :priya)
    assert_equal [ "class_scope", 422 ], refusal { cancel(group_class, scope: "all_later") }

    result = cancel(group_class)
    assert_equal [ "cancelled", "coach", now ], group_class.reload.then { [ _1.status, _1.cancelled_reason, _1.cancelled_at ] }
    assert_equal [ "Marcus Tan", "Priya Lim" ], result.told_names
    told = Notification.where(user: users(:marcus), kind: "class_cancelled").sole.data
    assert_equal [ "coach", false, [ "2026-12-16T08:00:00+08:00" ], [ "Marcus Tan" ], "Beginners' clinic" ],
                 told.values_at("reason", "every_week", "starts_at", "learner_names", "title")
    assert_not held?("2026-12-16 08:00", "2026-12-16 09:30")
    assert_equal [ "class_started", 409 ], refusal { cancel(group_class) }
    assert_equal [ "class_started", 409 ], refusal { leave(group_class, :marcus, marcus) }
    assert_equal [ :cancelled, "Daniel cancelled this class" ], page(group_class, :marcus).then { [ _1.state, _1.title ] }
  end

  test "cancelling one week of a weekly class frees that week only" do
    first = make_class(repeats: true)
    series = first.group_class_series
    join(first, :marcus)
    second = series.group_classes.find_by!(starts_at: t("2026-12-23 08:00"))

    assert_equal [ "Marcus Tan" ], cancel(second).told_names
    assert_equal %w[open cancelled open open], statuses(series)
    assert_equal [ "active", nil ], series.reload.then { [ _1.status, _1.ends_on ] }
    assert_not held?("2026-12-23 08:00", "2026-12-23 09:30")
    assert held?("2026-12-30 08:00", "2026-12-30 09:30")
    assert held?("2027-03-10 08:00", "2027-03-10 09:30"), "a week not made yet"

    travel_to(t("2026-12-20 03:23")) { ExtendWeeklyClassesJob.perform_now }
    assert_equal [ "cancelled" ], series.group_classes.where(starts_at: t("2026-12-23 08:00")).pluck(:status), "it isn't made again"
  end

  test "cancelling this and all later classes ends the weekly class the day before, and from its first week cancels it" do
    first = make_class(repeats: true)
    series = first.group_class_series
    join(first, :marcus)
    third = series.group_classes.find_by!(starts_at: t("2026-12-30 08:00"))

    cancel(third, scope: "all_later")
    assert_equal %w[open open cancelled cancelled], statuses(series)
    assert_equal [ "active", Date.new(2026, 12, 29) ], series.reload.then { [ _1.status, _1.ends_on ] }
    assert held?("2026-12-23 08:00", "2026-12-23 09:30")
    assert_not held?("2026-12-30 08:00", "2026-12-30 09:30")
    assert_not held?("2027-03-10 08:00", "2027-03-10 09:30"), "no later week is held"
    told = Notification.where(user: users(:marcus), kind: "class_cancelled").sole.data
    assert_equal [ true, [ "2026-12-30T08:00:00+08:00", "2027-01-06T08:00:00+08:00" ] ], told.values_at("every_week", "starts_at")

    cancel(first, scope: "all_later")
    assert_equal %w[cancelled cancelled cancelled cancelled], statuses(series)
    assert_equal "cancelled", series.reload.status
    assert_not held?("2026-12-16 08:00", "2026-12-16 09:30")
    assert_equal :cancelled, page(series.class_to_show(now), nil).state
    travel_to(t("2026-12-20 03:23")) { ExtendWeeklyClassesJob.perform_now }
    assert_equal 4, series.group_classes.count
  end

  test "a holiday cancels the classes in its dates and tells their students; the review lists them first" do
    first = make_class(repeats: true)
    series = first.group_class_series
    join(first, :marcus)
    empty = make_class(starts_at: "2026-12-31T08:00:00+08:00", title: "Year-end clinic")   # a one-off class nobody is in

    review = Coach::HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 29), ends_on: Date.new(2026, 12, 31), now: now).call
    assert_equal [ [ "Beginners' clinic", "2026-12-30T08:00:00+08:00", "Cancelled. Its student is told, and nobody is charged." ],
                   [ "Year-end clinic", "2026-12-31T08:00:00+08:00", "Cancelled. Nobody has joined yet." ] ],
                 review[:classes].map { _1.values_at(:title, :starts_at, :outcome) }
    assert_equal %w[open open open open], statuses(series), "the review changes nothing"

    done = Holidays::Set.new(coach, starts_on: Date.new(2026, 12, 29), ends_on: Date.new(2026, 12, 31), now: now).call[:done]
    # The sample week's own lesson on Thu 31 Dec is in the dates too.
    assert_equal [ "1 lesson and 2 classes cancelled",
                   "Beginners' clinic on Wed 30 Dec and Year-end clinic on Thu 31 Dec are cancelled. "                    "Their students have been told, and nobody is charged." ], [ done[:title], done[:lines].last ]
    assert_equal %w[open open cancelled open], statuses(series)
    assert_equal [ "holiday", "holiday" ], [ series.group_classes.find_by!(starts_at: t("2026-12-30 08:00")), empty.reload ].map(&:cancelled_reason)
    told = Notification.where(user: users(:marcus), kind: "class_cancelled").sole.data
    assert_equal [ "holiday", [ "2026-12-30T08:00:00+08:00" ] ], told.values_at("reason", "starts_at")
    assert_includes page(empty, nil).intro, "Daniel is away then."
  end

  test "at 8 pm the night before, a class with fewer students than it needs is cancelled and everyone is told" do
    small = make_class                                                          # Wed 16 Dec, needs 2
    join(small, :marcus)
    enough = make_class(starts_at: "2026-12-16T10:00:00+08:00", min_students: 1, title: "Open clinic")
    join(enough, :priya)
    later = make_class(starts_at: "2026-12-18T08:00:00+08:00", title: "Friday clinic")   # Fri 18 Dec, nobody in it

    assert_empty GroupClasses::MinimumCheck.call(now: t("2026-12-14 20:00")), "two nights before"
    assert_equal [ small ], GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00"))
    assert_equal [ "cancelled", "too_few" ], small.reload.then { [ _1.status, _1.cancelled_reason ] }
    assert_equal %w[open open], [ enough, later ].map { _1.reload.status }
    assert_equal "too_few", Notification.where(user: users(:marcus), kind: "class_cancelled").sole.data["reason"]
    coach_told = Notification.where(user: users(:daniel), kind: "class_too_few").sole.data
    assert_equal [ "Beginners' clinic", 1, 2, false ], coach_told.values_at("title", "joined", "min_students", "weekly")
    assert_empty GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00")), "a second run changes nothing"

    cancelled = page(small, :marcus)
    assert_equal "This class isn't going ahead", cancelled.title
    assert_includes cancelled.intro, "Fewer than 2 students had joined by 8 pm the night before, so it was cancelled. Nobody is charged."

    travel_to(t("2026-12-17 20:00")) { CancelSmallClassesJob.perform_now }
    assert_equal [ "cancelled", "too_few" ], later.reload.then { [ _1.status, _1.cancelled_reason ] }
    assert_equal 1, Notification.where(kind: "class_cancelled").count, "nobody was in it, so nobody else is told"
  end

  test "each week of a weekly class is checked on its own: a week with nobody is cancelled and its time is free" do
    first = make_class(repeats: true)
    series = first.group_class_series
    GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00"))

    assert_equal %w[cancelled open open open], statuses(series)
    assert_equal "active", series.reload.status
    assert_not held?("2026-12-16 08:00", "2026-12-16 09:30")
    assert held?("2026-12-23 08:00", "2026-12-23 09:30")
    assert_equal true, Notification.where(user: users(:daniel), kind: "class_too_few").sole.data["weekly"]
  end

  test "the check runs daily at 8:00 pm Singapore time in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      assert_equal [ "CancelSmallClassesJob", "0 20 * * * Asia/Singapore" ], config.fetch(env).fetch("cancel_small_classes").values_at("class", "schedule")
    end
  end

  test "the page asks before cancelling a place: just this class or the entire series for a weekly class" do
    once = make_class(starts_at: "2026-12-18T08:00:00+08:00", title: "Friday clinic")
    join(once, :marcus)
    learner = page(once, :marcus).my_learners.sole
    assert_equal [ "Cancel your place", "Cancel your place in this class?", nil, [ [ "this_class", "Yes, cancel the place" ] ] ],
                 [ learner.button, learner.question, learner.note, learner.choices ]

    first = make_class(repeats: true)
    join(first, :marcus)
    learner = page(first, :marcus).my_learners.sole
    assert_equal [ "Do you want to cancel just this class, or the entire series?",
                   "Just this class is Wed 16 Dec. The entire series is every Wednesday from then on.",
                   [ [ "this_class", "Just this class" ], [ "every_week", "The entire series" ] ] ],
                 [ learner.question, learner.note, learner.choices ]

    leave(first, :marcus, marcus)
    away = page(first, :marcus)
    assert_equal :joined, away.state
    assert_equal "Daniel has been told. Marcus Tan is in Beginners' clinic every Wednesday, 8:00 am. " \
                 "Marcus Tan has cancelled Wed 16 Dec and keeps the weeks after it.", away.intro
    assert_equal [ "Cancel the entire series?", "You have already cancelled Wed 16 Dec.", [ [ "every_week", "Yes, cancel the entire series" ] ] ],
                 away.my_learners.sole.then { [ _1.question, _1.note, _1.choices ] }
    assert_empty GroupClasses::Page.new(first.reload, users(:marcus), now: t("2026-12-16 08:00")).my_learners, "not once it has started"
  end
end
