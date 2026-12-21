require "test_helper"

# Hiding a class from a student, and the classes on the coach's booking page (spec, "Who can find a
# class" and "Hiding a class from a student", Joshua, 11 Dec 2026). Lisa and Marcus are Chloe's parents;
# Lisa books for her.
class GroupClasses::HidingTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def chloe = learners(:chloe)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    [ users(:lisa), users(:marcus) ].each { GuardianLink.create!(parent: _1, learner: chloe) }
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: chloe, joined_on: Date.new(2026, 9, 1))
    %i[priya nina].each do |name|
      CoachStudent.create!(coach_profile: coach, payer: users(name), learner: learners(name), joined_on: Date.new(2026, 9, 1))
    end
  end

  # A 90-minute class on Wed 16 Dec for up to 4, needing 2, that anyone can find.
  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic", prerequisite: "Can hit 10 rallies in a row", listed: true,
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
  end

  def hiding(group_class) = GroupClasses::Hiding.new(group_class, now: now)
  def hidden?(group_class, user) = GroupClasses::Hiding.hidden_from?(group_class, users(user), now: now)
  def join(group_class, user, **who) = GroupClasses::Join.new(group_class, users(user), now: now, **who).call
  def listed(user = nil, at: now) = GroupClasses::Listed.call(coach, (users(user) if user), now: at)
  def choice(group_class, learner) = hiding(group_class).students.find { _1[:learner_id] == learner.id }

  def refusal
    yield
    nil
  rescue Requests::Refused => e
    e.code
  end

  test "a coach can't join their own class" do
    assert_equal "class_own", refusal { join(make_class, :daniel, myself: true) }
  end

  test "a class hidden from a child is hidden from both parents, and from nobody else" do
    group_class = make_class
    hiding(group_class).save([ chloe.id ])
    assert_equal [ true, true, false ], %i[lisa marcus priya].map { hidden?(group_class, _1) }
    assert_not GroupClasses::Hiding.hidden_from?(group_class, nil, now: now)
    assert_equal [ "Chloe" ], GroupClasses::Details.call(group_class, now: now)[:hidden_from]
    assert_equal "class_gone", refusal { join(group_class, :lisa, child_names: [ "Chloe" ]) }

    # Saving is the whole list: Chloe can see it again.
    hiding(group_class).save([ learners(:priya).id ])
    assert_equal [ false, true ], %i[lisa priya].map { hidden?(group_class, _1) }
  end

  test "it can't be hidden from someone in it, or from a child whose family is" do
    group_class = make_class
    join(group_class, :lisa, myself: true)
    join(group_class, :priya, myself: true)
    assert_equal "Someone in the family has a place in it", choice(group_class, chloe)[:why_not]
    assert_equal "Has a place in it", choice(group_class, learners(:priya))[:why_not]
    assert_nil choice(group_class, learners(:nina))[:why_not]
    assert_equal "class_hide_place", refusal { hiding(group_class).save([ chloe.id ]) }
    assert_equal "class_hide_student", refusal { hiding(group_class).save([ learners(:alex).id ]) }
    assert_equal 0, GroupClassHiding.count
  end

  test "a parent linked to the child later keeps the page of a class they are in already" do
    GuardianLink.where(parent: users(:marcus)).delete_all
    one_off = make_class
    weekly = make_class(repeats: true, starts_at: "2026-12-14T10:00:00+08:00")
    [ one_off, weekly ].each do |group_class|
      join(group_class, :marcus, myself: true)
      hiding(group_class).save([ chloe.id ])
    end
    GuardianLink.create!(parent: users(:marcus), learner: chloe)
    [ one_off, weekly ].each { |group_class| assert_equal [ true, false ], %i[lisa marcus].map { hidden?(group_class, _1) } }
  end

  test "a weekly class is hidden for every week, and not from someone in a later week" do
    first = make_class(repeats: true)
    series = first.group_class_series
    hiding(first).save([ chloe.id ])
    assert series.group_classes.all? { hidden?(_1, :lisa) }
    assert_empty listed(:lisa)

    join(first, :priya, myself: true)
    GroupClasses::Leave.new(first, users(:priya), learner_id: learners(:priya).id, scope: "this_class", now: now).call
    assert_equal "Has a place in it", choice(first, learners(:priya))[:why_not]
  end

  test "hiding a full class takes them off its waiting list, without telling them" do
    group_class = make_class(capacity: 2)
    %i[priya marcus].each { join(group_class, _1, myself: true) }
    CoachStudent.where(payer: users(:marcus)).delete_all
    GuardianLink.where(parent: users(:marcus)).delete_all
    GroupClasses::JoinWaitingList.new(group_class, users(:nina), way: "automatic", now: now, myself: true).call
    GroupClasses::JoinWaitingList.new(group_class, users(:lisa), way: "tell", now: now, child_names: [ "Chloe" ]).call
    assert_no_difference("Notification.count") { hiding(group_class).save([ chloe.id ]) }
    assert_equal [ users(:nina) ], GroupClassWait.waiting.map(&:payer)
    assert_equal "closed", GroupClassWait.find_by(payer: users(:lisa)).status
  end

  test "a class that has started can't be hidden any more" do
    group_class = make_class
    late = GroupClasses::Hiding.new(group_class, now: t("2026-12-16 08:01"))
    assert_equal "class_started", refusal { late.save([ chloe.id ]) }
  end

  test "the booking page lists the classes anyone can find, soonest first, with their places and prices" do
    make_class(title: "Only with the link", starts_at: "2026-12-15T08:00:00+08:00", listed: false)
    make_class
    weekly = make_class(title: "", repeats: true, starts_at: "2026-12-14T10:00:00+08:00", capacity: 2, prerequisite: "",
                        rates: [ { students: 2, hourly_rate_cents: 6000 } ])
    %i[priya nina].each { join(weekly, _1, myself: true) }

    full, open = listed
    assert_equal [ "Tennis group class", "Every Monday, 10:00 am · 1 h 30 min", "Full. You can join the waiting list.",
                   "Each student pays S$90.", nil, "/g/#{weekly.shared_code}" ],
                 [ full.title, full.when_line, full.places_line, full.price_line, full.first_line, full.path ]
    assert_equal [ "Beginners' clinic", "Wed 16 Dec, 8:00 am · 1 h 30 min", "Kallang Tennis Centre", "4 of 4 places left",
                   "Each student pays S$90 with 2 in the class, S$75 with 3 or S$82.50 with 4.",
                   "What you need first: Can hit 10 rallies in a row" ],
                 [ open.title, open.when_line, open.location_name, open.places_line, open.price_line, open.first_line ]
    assert_equal "Your place is booked", listed(:priya).first.places_line
    assert_equal [ "Tennis group class" ], listed(at: t("2026-12-16 08:00")).map(&:title)
  end

  test "a class hidden from a student is left off the booking page for them only" do
    group_class = make_class
    weekly = make_class(title: "Weekly", repeats: true, starts_at: "2026-12-14T10:00:00+08:00")
    hiding(group_class).save([ learners(:nina).id ])
    assert_equal [ "Weekly" ], listed(:nina).map(&:title)
    hiding(weekly).save([ learners(:nina).id ])
    assert_empty listed(:nina)
    assert_equal [ "Weekly", "Beginners' clinic" ], listed(:priya).map(&:title)
  end
end
