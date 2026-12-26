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

  def cancel(group_class, scope: "this_class", at: now, reason: "other", detail: "unwell", note: nil)
    GroupClasses::Cancel.new(coach, group_class, scope: scope, reason: reason, detail: detail, note: note, now: at).call
  end

  def details(group_class, at: now) = GroupClasses::Details.call(group_class.reload, now: at)

  def class_points = PenaltyPoint.where.not(group_class_id: nil)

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

  test "a class somebody joined since the coach asked to cancel it empty: nothing is cancelled, and the coach reads why" do
    group_class = make_class
    join(group_class, :marcus)
    r = assert_raises(Requests::Refused) { cancel(group_class, reason: nil, detail: nil) }
    assert_equal [ "invalid_reason", "Somebody has joined by now, so nothing is cancelled. To cancel, choose Cancel class again and say why." ],
                 [ r.code, r.message ]
    assert_equal "open", group_class.reload.status
  end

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
    travel 1.second   # Priya's place is made after Marcus's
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

  test "a class follows the lesson rules: the coach not able to make it less than 24 hours before gets one point for the class" do
    group_class = make_class                                                    # Wed 16 Dec, 8:00 am
    join(group_class, :marcus)
    travel 1.second   # Priya's place is made after Marcus's
    join(group_class, :priya)
    assert_equal [ "invalid_reason", 422 ], refusal { cancel(group_class, reason: "weather") }, "weather, more than 2 hours before"
    assert_equal [ "invalid_reason", 422 ], refusal { cancel(group_class, reason: "student_asked") }
    assert_equal [ "invalid_reason", 422 ], refusal { cancel(group_class, reason: nil) }
    assert_equal [ "invalid_reason", 422 ], refusal { cancel(group_class, detail: "bored") }, "not one of the whys"
    assert_equal [ "reason_needed", 422 ], refusal { cancel(group_class, note: "x" * 301) }
    assert_equal "open", group_class.reload.status

    whys = [ { detail: "unwell", label: "Sick" }, { detail: "family_emergency", label: "Family emergency" },
             { detail: "cant_make_it", label: "No longer able to make it" } ]
    other = { reason: "other", label: "I'm not able to make it", penalty_line: nil, details: whys, shown: "1-0" }
    assert_equal [ { scope: "this_class", label: "Cancel this class", reasons: [ other ] } ],
                 details(group_class, at: t("2026-12-15 08:00"))[:cancel_choices], "exactly 24 hours before: no point"
    late = "You get 1 penalty point, because the class is less than 24 hours away."
    assert_equal [ { reason: "weather", label: "Weather", penalty_line: "No penalty point: weather cancellations don't count.", details: [], shown: "1-0" },
                   other.merge(penalty_line: late, shown: "1-1") ],
                 details(group_class, at: t("2026-12-16 06:00"))[:cancel_choices].sole[:reasons]

    at = t("2026-12-15 08:01")
    result = cancel(group_class, at: at)
    assert_equal [ 1, "Class cancelled. Marcus Tan and Priya Lim have been told. You got 1 penalty point." ], [ result.points, result.said ]
    point = coach.penalty_points.sole
    assert_equal [ group_class, nil, "cancelled_within_24_hours", at ], [ point.group_class, point.lesson, point.reason, point.given_at ]
    assert_equal [ "coach", "unwell", nil ], group_class.reload.then { [ _1.cancelled_reason, _1.cancelled_detail, _1.cancelled_note ] }
    told = Notification.where(user: users(:marcus), kind: "class_cancelled").sole.data
    assert_equal [ "unwell", nil ], told.values_at("detail", "note")
    assert_equal({ "reason" => "coach", "detail" => "unwell" }, group_class.events.find_by!(kind: "cancelled").data)
    assert_equal "You cancelled this class. The students were told, and nobody was charged. You got 1 penalty point. " \
                 "Your reason: Sick.", details(group_class)[:cancelled_line]
    assert_includes page(group_class, :marcus).intro, "Daniel's reason: Sick. Nobody is charged."
  end

  test "the why is optional, and words typed in an older app are still kept and shown" do
    no_why = make_class
    join(no_why, :marcus)
    cancel(no_why, detail: nil)
    assert_equal "You cancelled this class. Its student was told, and nobody was charged.", details(no_why)[:cancelled_line]
    assert page(no_why, :marcus).intro.start_with?("Nobody is charged.")

    typed = make_class(starts_at: "2026-12-17T08:00:00+08:00")
    join(typed, :marcus)
    cancel(typed, detail: nil, note: " The court is closed ")
    assert_equal [ nil, "The court is closed" ], typed.reload.then { [ _1.cancelled_detail, _1.cancelled_note ] }
    assert details(typed)[:cancelled_line].end_with?("Your reason: \"The court is closed\".")
    assert_includes page(typed, :marcus).intro, "Daniel's reason: \"The court is closed\". Nobody is charged."
  end

  test "weather, and a class nobody is in, get no point; weather cancels one class from 2 hours before" do
    rained = make_class
    join(rained, :marcus)
    result = cancel(rained, reason: "weather", at: t("2026-12-16 06:00"))
    assert_equal [ 0, "Class cancelled. Marcus Tan has been told." ], [ result.points, result.said ]
    assert_equal [ "weather", nil ], rained.reload.then { [ _1.cancelled_reason, _1.cancelled_detail ] }, "weather keeps no why"
    assert_equal "weather", Notification.where(user: users(:marcus), kind: "class_cancelled").sole.data["reason"]
    assert_equal "You cancelled this class for the weather. Its student was told, and nobody was charged.", details(rained)[:cancelled_line]
    assert_equal [ "Daniel cancelled this class", true ],
                 page(rained, :marcus).then { [ _1.title, _1.intro.start_with?("It was cancelled for the weather. Nobody is charged.") ] }

    empty = make_class(starts_at: "2026-12-16T10:00:00+08:00", title: "Open clinic")
    assert_equal [ [] ], details(empty, at: t("2026-12-16 09:00"))[:cancel_choices].pluck(:reasons), "nobody to give a reason to"
    assert_equal 0, cancel(empty, reason: nil, detail: nil, at: t("2026-12-16 09:00")).points

    weekly = make_class(repeats: true, starts_at: "2026-12-17T08:00:00+08:00", title: "Thursday clinic")
    join(weekly, :priya)
    at = t("2026-12-17 07:00")
    assert_equal [ %w[weather other], %w[other] ], details(weekly, at: at)[:cancel_choices].map { |c| c[:reasons].pluck(:reason) }
    assert_equal "You get 1 penalty point, because the class on Thu 17 Dec is less than 24 hours away.",
                 details(weekly, at: at)[:cancel_choices].last[:reasons].sole[:penalty_line]
    assert_equal [ "invalid_reason", 422 ], refusal { cancel(weekly, scope: "all_later", reason: "weather", at: at) }
    result = cancel(weekly, scope: "all_later", at: at)
    assert_equal [ 1, [ weekly ] ], [ result.points, class_points.map(&:group_class) ], "one point, for the week less than 24 hours away"
    assert_equal 0, coach.penalty_points.where.not(lesson_id: nil).count
  end

  test "a class nobody is in any more gets no point, on its own or as the first week of a weekly class that is cancelled" do
    left = make_class                                                           # Wed 16 Dec, 8:00 am
    join(left, :marcus)
    leave(left, :marcus, marcus)
    result = cancel(left, at: t("2026-12-16 07:00"))
    assert_equal [ 0, "Class cancelled." ], [ result.points, result.said ]

    first = make_class(repeats: true, starts_at: "2026-12-17T08:00:00+08:00", title: "Thursday clinic")
    join(first, :marcus)
    leave(first, :marcus, marcus)
    assert_equal first.group_class_series.group_classes.count - 1, places_of(marcus, first.group_class_series), "still in every later week"
    at = t("2026-12-17 07:00")
    assert_nil details(first, at: at)[:cancel_choices].last[:reasons].sole[:penalty_line]
    result = cancel(first, scope: "all_later", at: at)
    assert_equal [ 0, "This class and all future ones are cancelled. Marcus Tan has been told." ], [ result.points, result.said ]
    assert_equal 0, coach.penalty_points.count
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

  test "cancelling this and all future classes ends the weekly class the day before, and from its first week cancels it" do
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
    assert_equal "Daniel is away then. Nobody is charged. Ask Daniel if another class is coming up.", page(empty, nil).intro
    week = series.group_classes.find_by!(starts_at: t("2026-12-30 08:00"))
    assert_equal "Daniel is away then. Nobody is charged. The class is back on Wed 6 Jan, 8:00 am.", page(week, :marcus).intro
    # The weekly class has ended since: nothing comes after that week.
    GroupClasses::Cancel.new(coach, series.group_classes.find_by!(starts_at: t("2027-01-06 08:00")), scope: "all_later", reason: "other", now: now).call
    assert_equal "Daniel is away then. Nobody is charged. Ask Daniel if another class is coming up.", page(week, :marcus).intro
  end

  # Weeks are made 4 weeks ahead, so a holiday near or past the last of them leaves no later class to name.
  test "a holiday that reaches past the weeks made says when the class is back, and the coach reads of the later weeks" do
    travel_to now   # the notice names the next class still to come
    first = make_class(repeats: true)                                          # Wed 16, 23 and 30 Dec and 6 Jan, 8:00 am
    series = first.group_class_series
    join(first, :marcus)
    dates = { starts_on: Date.new(2027, 1, 5), ends_on: Date.new(2027, 1, 21) }
    review = Coach::HolidayPreview.new(coach, **dates, now: now).call
    assert_includes review[:what_happens], "Beginners' clinic has no class from Wed 13 Jan to Wed 20 Jan. Its students are told 4 weeks before."
    one_day = Coach::HolidayPreview.new(coach, starts_on: Date.new(2027, 5, 5), ends_on: Date.new(2027, 5, 5), now: now).call
    assert_includes one_day[:what_happens], "Beginners' clinic has no class on Wed 5 May. Its students are told 4 weeks before."
    assert_not(Coach::HolidayPreview.new(coach, starts_on: Date.new(2027, 5, 6), ends_on: Date.new(2027, 5, 6), now: now).call[:what_happens].any? { _1.include?("clinic") })

    Holidays::Set.new(coach, **dates, now: now).call
    back = "Daniel is away then. Nobody is charged. The class is back on Wed 27 Jan, 8:00 am."
    week = series.group_classes.find_by!(starts_at: t("2027-01-06 08:00"))
    assert_equal back, page(week, :marcus).intro
    told = Notification.where(user: users(:marcus), kind: "class_cancelled").sole
    assert_equal "Beginners' clinic is cancelled on Wed 6 Jan, 8:00 am. #{back}", Push::Words.for(told).body

    series.reload.update!(ends_on: Date.new(2027, 1, 20))
    assert_equal "Daniel is away then. Nobody is charged. Ask Daniel if another class is coming up.", page(week, :marcus).intro
  end

  test "the last class of a weekly class is given up as one class, and isn't said to be every week" do
    first = make_class(repeats: true)
    series = first.group_class_series
    join(first, :marcus)
    GroupClasses::Cancel.new(coach, series.group_classes.find_by!(starts_at: t("2026-12-23 08:00")), scope: "all_later", reason: "other", now: now).call
    last = page(first.reload, :marcus)
    mine = last.my_learners.sole
    assert_equal [ "Cancel your place on Wed 16 Dec, 8:00 am?", "It's the last class.", [ [ "this_class", "Yes, cancel the place" ] ] ], [ mine.question, mine.note, mine.choices ]
    assert_equal "Wed 16 Dec is the last class.", page(first, :priya).weekly_line
  end

  test "a cancelled week's screen says nothing of what filling it takes" do
    first = make_class(repeats: true)
    join(first, :marcus)
    said = -> { GroupClasses::Details.call(first.reload, now: now)[:lines] }
    assert_includes said.call, "This time is held for the class every week, so nobody else can book it."
    GroupClasses::Cancel.new(coach, first, scope: "this_class", reason: "other", now: now).call
    assert_empty said.call
  end

  test "a holiday that takes someone's lessons and class is one notice, also when its dates are changed" do
    travel_to now   # the notice names the next class still to come
    first = make_class(repeats: true)
    join(first, :marcus)
    lesson = ->(at) { create_confirmed(learner: :marcus, starts_at: t(at), ends_at: t(at) + 1.hour) }
    lesson.("2026-12-23 14:00")
    lesson.("2026-12-16 14:00")
    about = -> { Notification.where(user: users(:marcus), kind: %w[coach_holiday coach_holiday_changed class_cancelled]).order(:created_at).map(&:body) }

    Holidays::Set.new(coach, starts_on: Date.new(2026, 12, 23), ends_on: Date.new(2026, 12, 23), now: now).call
    assert_equal [ "Daniel is away Wed 23 Dec. Cancelled Wed 23 Dec. Nothing is charged. " \
                   "Beginners' clinic is cancelled on Wed 23 Dec, 8:00 am. Nobody is charged. The class is back on Wed 30 Dec, 8:00 am." ], about.call

    travel 1.second   # so the second notice comes after the first
    Holidays::Change.new(coach.coach_holidays.find_by!(starts_on: "2026-12-23"), now: now, starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 23)).call
    assert_equal 2, about.call.size
    assert_includes about.call.last, "Cancelled Wed 16 Dec. Beginners' clinic is cancelled on Wed 16 Dec, 8:00 am. Nobody is charged."
  end

  test "removing the holiday leaves its classes cancelled, and the review and the end say which" do
    series = make_class(repeats: true).group_class_series                      # Wed 16, 23 and 30 Dec and 6 Jan, 8:00 am
    make_class(starts_at: "2026-12-31T08:00:00+08:00", title: "Year-end clinic")
    dates = { starts_on: Date.new(2026, 12, 22), ends_on: Date.new(2026, 12, 23) }
    set = ->(first, last) { Holidays::Set.new(coach, starts_on: first, ends_on: last, now: now).call && CoachHoliday.find_by!(coach_profile: coach, starts_on: first) }
    CoachHoliday.where(coach_profile: coach).destroy_all

    holiday = set.(Date.new(2026, 12, 22), Date.new(2026, 12, 31))
    stay = "3 classes stay cancelled: Beginners' clinic on Wed 23 Dec and Wed 30 Dec and Year-end clinic on Thu 31 Dec. To run them, make them again."
    lines = Holidays::Change.new(holiday, now: now).preview[:what_happens]
    assert_equal [ stay, Coach::HolidayLines::POINTS_STAY ], lines.last(2)
    # Shorter, only the days the new dates leave out count.
    assert_includes Holidays::Change.new(holiday, now: now, **dates).preview[:what_happens],
                    "2 classes stay cancelled: Beginners' clinic on Wed 30 Dec and Year-end clinic on Thu 31 Dec. To run them, make them again."
    week = series.group_classes.find_by!(starts_at: t("2026-12-30 08:00"))
    assert_equal "Daniel is away then. Nobody is charged. The class is back on Wed 6 Jan, 8:00 am.", page(week, nil).intro
    assert_includes Holidays::Change.new(holiday, now: now).call[:done][:lines], stay
    assert_equal %w[open cancelled cancelled open], statuses(series)
    assert_equal "Daniel had planned to be away. Nobody is charged. The class is back on Wed 6 Jan, 8:00 am.", page(week, nil).intro

    # Made again and cancelled by a second holiday, the class is said once; one that has started isn't said.
    make_class(starts_at: "2026-12-23T08:00:00+08:00", title: "Beginners' clinic")
    again = set.(Date.new(2026, 12, 23), Date.new(2026, 12, 23))
    assert_includes Holidays::Change.new(again, now: now).preview[:what_happens],
                    "1 class stays cancelled: Beginners' clinic on Wed 23 Dec. To run it, make it again."
    assert_not(Holidays::Change.new(again, now: t("2026-12-23 09:00")).preview[:what_happens].any? { _1.include?("cancelled:") })
  end

  test "a holiday set less than 24 hours before a class with a student in it gets one point for it" do
    soon = make_class                                                           # Wed 16 Dec, 8:00 am
    join(soon, :marcus)
    make_class(starts_at: "2026-12-16T10:00:00+08:00", title: "Open clinic")   # nobody is in it
    far = make_class(starts_at: "2026-12-17T10:00:00+08:00", title: "Thursday clinic")
    join(far, :priya)
    at = t("2026-12-15 09:00")
    dates = { starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 17) }

    review = Coach::HolidayPreview.new(coach, **dates, now: at).call
    assert_equal [ [ "Beginners' clinic", true, "Cancelled. Its student is told, and nobody is charged. You get 1 penalty point." ],
                   [ "Open clinic", false, "Cancelled. Nobody has joined yet." ],
                   [ "Thursday clinic", false, "Cancelled. Its student is told, and nobody is charged." ] ],
                 review[:classes].map { _1.values_at(:title, :within_24_hours, :outcome) }
    assert_not_includes review[:what_happens], Coach::HolidayLines::ALL_FAR
    assert_equal 0, class_points.count, "the review changes nothing"

    Holidays::Set.new(coach, **dates, now: at).call
    point = class_points.sole
    assert_equal [ soon, "holiday_within_24_hours", at ], [ point.group_class, point.reason, point.given_at ]
    assert_equal "Cancelled for your holiday. Its student was told, and nobody was charged. You got 1 penalty point.",
                 details(soon)[:cancelled_line]
    assert_equal "Cancelled for your holiday. Its student was told, and nobody was charged.", details(far)[:cancelled_line]
    assert_equal "Cancelled for your holiday. Nobody was in it.", details(coach.group_classes.find_by!(title: "Open clinic"))[:cancelled_line]
  end

  test "at 8 pm the night before, a class with fewer students than it needs is cancelled and everyone is told" do
    small, enough, later = travel_to(now) do
      [ make_class,                                                             # Wed 16 Dec, needs 2
        make_class(starts_at: "2026-12-16T10:00:00+08:00", min_students: 1, title: "Open clinic"),
        make_class(starts_at: "2026-12-18T08:00:00+08:00", title: "Friday clinic") ]   # Fri 18 Dec, nobody in it
    end
    join(small, :marcus)
    join(enough, :priya)

    assert_empty GroupClasses::MinimumCheck.call(now: t("2026-12-14 20:00")), "two nights before"
    assert_equal [ small ], GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00"))
    assert_equal [ "cancelled", "too_few" ], small.reload.then { [ _1.status, _1.cancelled_reason ] }
    assert_equal %w[open open], [ enough, later ].map { _1.reload.status }
    assert_equal "too_few", Notification.where(user: users(:marcus), kind: "class_cancelled").sole.data["reason"]
    coach_told = Notification.where(user: users(:daniel), kind: "class_too_few").sole.data
    assert_equal [ "Beginners' clinic", 1, 2, false, "night_before" ], coach_told.values_at("title", "joined", "min_students", "weekly", "check")
    assert_nil small.window_check_at, "a 24-hour window has closed by 8 pm: one check only"
    assert_empty GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00")), "a second run changes nothing"

    cancelled = page(small, :marcus)
    assert_equal "This class isn't going ahead", cancelled.title
    assert_includes cancelled.intro, "Fewer than 2 students had joined by 8 pm the night before. Nobody is charged."

    travel_to(t("2026-12-17 20:00")) { CancelSmallClassesJob.perform_now }
    assert_equal [ "cancelled", "too_few" ], later.reload.then { [ _1.status, _1.cancelled_reason ] }
    assert_equal 1, Notification.where(kind: "class_cancelled").count, "nobody was in it, so nobody else is told"
  end

  test "a class that needs one student and has none reads that nobody had joined" do
    alone = travel_to(now) { make_class(min_students: 1) }
    assert_equal [ alone ], GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00"))
    assert_equal "Cancelled: nobody had joined by 8 pm the night before. Nobody was charged.", details(alone.reload)[:cancelled_line]
  end

  test "a class whose check fails is reported to staff, and the next one is checked all the same" do
    bad, good = travel_to(now) { [ make_class, make_class(starts_at: "2026-12-16T10:00:00+08:00", title: "Open clinic") ] }
    close = GroupClasses::Close.method(:call)
    failing = ->(classes, **with) { classes == [ bad ] ? raise(KeyError) : close.call(classes, **with) }

    reports = GroupClasses::Close.stub(:call, failing) do
      capture_error_reports(KeyError) { assert_equal [ good ], GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00")) }
    end
    assert_equal [ bad.id ], reports.map { _1.context[:class_not_checked] }
    assert_equal "open", bad.reload.status
    assert_equal [ bad ], GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:05")), "and it is tried again at the next run"
  end

  test "a class whose 8 pm check was missed is checked at the next run, until it starts" do
    small, friday = travel_to(now) { [ make_class, make_class(starts_at: "2026-12-18T08:00:00+08:00", title: "Friday clinic") ] }
    join(small, :marcus)

    # Nothing ran at 8 pm on Tue 15 Dec (the server was off): the first run after it is past midnight.
    assert_equal [ small ], GroupClasses::MinimumCheck.call(now: t("2026-12-16 00:10"))
    assert_equal [ "cancelled", "too_few" ], small.reload.then { [ _1.status, _1.cancelled_reason ] }
    assert_equal "night_before", Notification.where(user: users(:daniel), kind: "class_too_few").sole.data["check"]

    assert_empty GroupClasses::MinimumCheck.call(now: t("2026-12-18 08:00")), "a class that has started is left alone"
    assert_equal "open", friday.reload.status
  end

  test "the 8 pm check is given once: a class with enough at it, or made after it, runs when checked again later" do
    enough = travel_to(now) { make_class }
    %i[marcus priya].each { join(enough, _1) }

    assert_empty GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00"))
    made_late = travel_to(t("2026-12-15 21:00")) { make_class(starts_at: "2026-12-16T10:00:00+08:00", title: "Open clinic") }
    leave(enough, :priya, learners(:priya), at: t("2026-12-15 21:30"))
    assert_empty GroupClasses::MinimumCheck.call(now: t("2026-12-15 21:35"))
    assert_equal %w[open open], [ enough, made_late ].map { _1.reload.status }
  end

  test "each week of a weekly class is checked on its own: a week with nobody is cancelled and its time is free" do
    first = travel_to(now) { make_class(repeats: true) }
    series = first.group_class_series
    GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00"))

    assert_equal %w[cancelled open open open], statuses(series)
    assert_equal "active", series.reload.status
    assert_not held?("2026-12-16 08:00", "2026-12-16 09:30")
    assert held?("2026-12-23 08:00", "2026-12-23 09:30")
    assert_equal true, Notification.where(user: users(:daniel), kind: "class_too_few").sole.data["weekly"]
  end

  test "a class is checked once more when its cancellation window closes, if that is later than 8 pm the night before" do
    coach.update!(cancellation_window_hours: 2)
    small, steady = travel_to(now) { [ make_class, make_class(starts_at: "2026-12-16T10:00:00+08:00", title: "Open clinic") ] }
    [ small, steady ].each { |c| %i[marcus priya].each { join(c, _1) } }
    assert_equal [ 2, t("2026-12-16 06:00"), t("2026-12-16 08:00") ],
                 [ small.cancellation_window_hours, small.window_check_at, steady.window_check_at ]
    assert_equal "Needs at least 2 students. If fewer have joined by 8 pm the night before, the class is cancelled and nobody is " \
                 "charged. It is checked again 2 hours before it starts, when your cancellation window closes.", details(small)[:lines].last
    assert_includes GroupClasses::Page.new(small, nil, now: now).minimum_line, "It is checked again 2 hours before it starts."

    assert_empty GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00")), "both have enough at 8 pm"
    leave(small, :priya, learners(:priya), at: t("2026-12-15 21:00"))
    assert_empty GroupClasses::MinimumCheck.at_window(now: t("2026-12-16 05:59")), "the window is still open"
    assert_equal [ small ], GroupClasses::MinimumCheck.at_window(now: t("2026-12-16 06:00"))
    assert_equal [ "cancelled", "too_few", t("2026-12-16 06:00") ], small.reload.then { [ _1.status, _1.cancelled_reason, _1.window_checked_at ] }
    assert_equal "window", Notification.where(user: users(:daniel), kind: "class_too_few").sole.data["check"]
    assert_equal "too_few", Notification.where(user: users(:marcus), kind: "class_cancelled").sole.data["reason"]
    assert_equal "Cancelled: fewer than 2 students were in it when your cancellation window closed. Nobody was charged.",
                 details(small)[:cancelled_line]
    assert_includes page(small, :marcus).intro, "Fewer than 2 students were in the class when free cancellation closed. Nobody is charged."

    # The other class has enough at its window, so it runs, even when a student leaves after it.
    assert_empty GroupClasses::MinimumCheck.at_window(now: t("2026-12-16 08:00"))
    assert_equal [ "open", t("2026-12-16 08:00") ], steady.reload.then { [ _1.status, _1.window_checked_at ] }
    leave(steady, :priya, learners(:priya), at: t("2026-12-16 08:30"))
    travel_to(t("2026-12-16 08:35")) { CancelSmallClassesJob.perform_now }
    assert_equal "open", steady.reload.status, "a class is given its window check once"
  end

  test "a class keeps the time the night before that ended free cancelling when it was made, whatever the coach picks later" do
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: 21 * 60)
    once, weekly = make_class, make_class(starts_at: "2026-12-17T10:00:00+08:00", repeats: true)
    coach.update!(cancellation_night_before_minute: nil)
    assert_equal [ t("2026-12-15 21:00"), t("2026-12-16 21:00") ], [ once, weekly ].map { _1.reload.cancellation_window_closes_at }
    # The next week is Thu 31 Dec: Daniel is on holiday on Thu 24 Dec.
    assert_equal t("2026-12-30 21:00"), weekly.group_class_series.group_classes.order(:starts_at).second.cancellation_window_closes_at
  end

  test "a class made after its last check says it runs with however many join, until it has enough" do
    evening = t("2026-12-15 20:30")
    late = travel_to(evening) { make_class }
    join(late, :marcus, at: evening)
    line = "This class runs with however many join. With fewer than 2 students, each pays S$90."
    said = -> { [ details(late, at: evening)[:lines], GroupClasses::Page.new(late.reload, nil, now: evening).minimum_line ] }
    assert_equal [ [ line ], line ], said.call
    assert_equal 9000, GroupClasses::Price.final_cents(late), "what one student pays"

    travel_to(t("2026-12-15 20:35")) { assert_empty GroupClasses::MinimumCheck.call(now: Time.current) }
    join(late, :priya, at: evening)
    assert_equal [ [], nil ], said.call
  end

  test "a class that needs only one student doesn't say fewer than 1" do
    evening = t("2026-12-15 20:30")
    late = travel_to(evening) { make_class(min_students: 1) }
    assert_empty details(late, at: evening)[:lines].grep(/fewer than/i)
    assert_nil GroupClasses::Page.new(late, nil, now: evening).minimum_line
    weekly = travel_to(evening) { make_class(min_students: 1, repeats: true, starts_at: "2026-12-16T14:00:00+08:00") }
    assert_empty details(weekly, at: evening)[:lines].compact.grep(/fewer than/i)
  end

  test "a class made between its two checks names the second one, and says it runs once that has passed" do
    coach.update!(cancellation_window_hours: 2)
    evening = t("2026-12-15 20:30")
    late = travel_to(evening) { make_class }
    second = "It is checked 2 hours before it starts: if fewer are in it then, it is cancelled and nobody is charged."
    assert_equal "Needs at least 2 students. #{second}", details(late, at: evening)[:lines].last
    assert_equal "This class needs at least 2 students. #{second}", GroupClasses::Page.new(late, nil, now: evening).minimum_line
  end

  test "a weekly class made too late for its first week's check says so for that week only" do
    evening = t("2026-12-15 20:30")
    first = travel_to(evening) { make_class(repeats: true) }
    line = "The class on Wed 16 Dec runs with however many join. With fewer than 2 students, each pays S$90."
    assert_equal line, details(first, at: evening)[:lines].last
    assert GroupClasses::Page.new(first, nil, now: evening).minimum_line.end_with?("nobody is charged for it. #{line}")
    later = first.group_class_series.group_classes.order(:starts_at).second
    assert_not_includes GroupClasses::Page.new(later, nil, now: evening).minimum_line, "however many"
  end

  test "which classes have the second check, and a weekly class keeps the window it was made with" do
    morning = { starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:30") }
    check = ->(**window) { GroupClasses::Details.second_check(GroupClass.new(**morning, **window)) }
    assert_nil check.(cancellation_window_hours: 24)
    assert_nil check.(cancellation_window_hours: 12), "8 pm the night before exactly: the first check is the last"
    assert_equal "6 hours before it starts", check.(cancellation_window_hours: 6)
    assert_nil check.(cancellation_window_hours: 24, cancellation_night_before_minute: 20 * 60)
    assert_equal "10 pm the night before", check.(cancellation_window_hours: 24, cancellation_night_before_minute: 22 * 60)

    coach.update!(cancellation_window_hours: 4)
    first = travel_to(now) { make_class(repeats: true) }
    series = first.group_class_series
    coach.update!(cancellation_window_hours: 48)
    travel_to(t("2026-12-20 03:23")) { ExtendWeeklyClassesJob.perform_now }
    assert_equal [ 4, [ 4 ], 5 ], [ series.cancellation_window_hours, series.group_classes.distinct.pluck(:cancellation_window_hours), series.group_classes.count ]

    # A class made after its window has closed isn't given that check.
    coach.update!(cancellation_window_hours: 6)
    made_late = travel_to(t("2026-12-18 05:00")) { make_class(starts_at: "2026-12-18T08:00:00+08:00", title: "Friday clinic") }
    assert_empty GroupClasses::MinimumCheck.at_window(now: t("2026-12-18 05:05"))
    assert_equal "open", made_late.reload.status
  end

  test "one job gives both checks every 5 minutes, in development and production, so a missed run is made up" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      assert_equal [ "CancelSmallClassesJob", "every 5 minutes" ], config.fetch(env).fetch("cancel_small_classes").values_at("class", "schedule")
      assert_not config.fetch(env).key?("check_class_windows")
    end
  end

  test "one week's own title stays with that week: what is about every week says the weekly class's" do
    first = make_class(repeats: true)
    first.update!(title: "Serves night")
    assert_equal "Beginners' clinic with Daniel Reyes", page(first, :marcus).title
    share = GroupClasses::Share.call(first)
    assert_equal "Beginners' clinic with Daniel Reyes", share[:heading]
    assert_includes share[:message], "I'm running a weekly group class, Beginners' clinic: every Wednesday"

    join(first, :marcus)
    joined = page(first, :marcus)
    assert_includes joined.intro, "You're in Beginners' clinic every Wednesday, 8:00 am."
    assert_equal "Serves night", joined.who_line
    leave(first, :marcus, marcus)
    leave(first, :marcus, marcus, scope: "every_week")
    assert_equal [ [ "class_joined", "Beginners' clinic" ], [ "class_left", "Serves night" ], [ "class_left", "Beginners' clinic" ] ],
                 Notification.where(user: users(:daniel)).order(:created_at).map { [ _1.kind, _1.data["title"] ] }
  end

  test "a weekly class's page names the days with no class, cancelled or skipped" do
    first = make_class(repeats: true)
    off = -> { page(first, :marcus).rows.to_h["No class on"] }
    assert_nil off.call
    started = GroupClasses::Page.new(first, users(:marcus), now: first.starts_at)
    assert_equal [ nil, "Wed 16 Dec" ], started.rows.to_h.values_at("Next class", "This class")
    weeks = first.group_class_series.group_classes.order(:starts_at).to_a
    cancel(weeks[1])
    assert_equal "Wed 23 Dec", off.call
    weeks[3].destroy!
    assert_equal "Wed 23 Dec and Wed 6 Jan", off.call
    assert_not_includes GroupClasses::Page.new(first, users(:marcus), now: first.starts_at).rows.to_h, "No class on"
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
                   "Just this class is Wed 16 Dec, 8:00 am. The entire series is every Wednesday from then on.",
                   [ [ "this_class", "Just this class" ], [ "every_week", "The entire series" ] ] ],
                 [ learner.question, learner.note, learner.choices ]

    leave(first, :marcus, marcus)
    away = page(first, :marcus)
    assert_equal :joined, away.state
    assert_equal "Daniel has been told. You're in Beginners' clinic every Wednesday, 8:00 am. " \
                 "You have cancelled Wed 16 Dec and keep the other weeks.", away.intro
    assert_equal [ "Cancel the entire series?", "You have already cancelled Wed 16 Dec.", [ [ "every_week", "Yes, cancel the entire series" ] ] ],
                 away.my_learners.sole.then { [ _1.question, _1.note, _1.choices ] }
    assert_empty GroupClasses::Page.new(first.reload, users(:marcus), now: t("2026-12-16 08:00")).my_learners, "not once it has started"
  end

  test "a later week's page doesn't call it the next class, and says who isn't coming and why" do
    first = make_class(repeats: true)
    join(first, :marcus)
    third = first.group_class_series.group_classes.order(:starts_at).third
    intro = -> { GroupClasses::Page.new(third.reload, users(:marcus), now: now, one_week: true).intro }
    assert_equal "Daniel has been told. You're in Beginners' clinic every Wednesday, 8:00 am.", intro.call

    leave(third, :marcus, marcus)
    assert_equal "Daniel has been told. You're in Beginners' clinic every Wednesday, 8:00 am. You have cancelled Wed 30 Dec and keep the other weeks.", intro.call

    travel_to(now) { StudentHoliday.create!(learner: marcus, set_by: users(:marcus), starts_on: "2026-12-29", ends_on: "2026-12-31") }
    assert_includes intro.call, "You are away on Wed 30 Dec and keep the other weeks."
  end

  test "Bring a friend counts the places there are every week, when this week has more" do
    first = make_class(repeats: true)
    %i[marcus priya].each { join(first, _1) }
    assert_match(/\A2 places are left\. /, page(first, :marcus).invite.line)

    leave(first, :priya, learners(:priya))
    invite = page(first, :marcus).invite
    assert_match(/\A2 places are left every week\. /, invite.line)
    assert_no_match(/left/, invite.message, "read later, in a chat, a count would no longer be true")
  end
end
