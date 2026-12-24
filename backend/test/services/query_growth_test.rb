require "test_helper"
require Rails.root.join("test/support/explore_world")

# Screens that list many people or lessons read them at once: they make as many database queries for
# four of them as for one. Sat 12 Dec 2026, 8:45 am.
class QueryGrowthTest < ActiveSupport::TestCase
  include ExploreWorld

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:new_coach)

  setup { travel_to now }

  # Queries the block asks the database, as in one request: the same query again is answered from memory. The same
  # rows asked for in another order count as the same: which order they come in is the database's, and chance.
  def queries(&block)
    ActiveRecord::Base.connection.clear_query_cache
    asked = Set.new
    counter = lambda do |*, payload|
      asked << [ payload[:sql], payload[:type_casted_binds].to_a.map(&:to_s).sort ] unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached]
    end
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { ActiveRecord::Base.cache(&block) }
    asked.size
  end

  # Makes one of whatever the block makes, then three more, and asks for the screen after each.
  def assert_no_growth(screen, count: :queries, &make)
    make.call(1)
    screen.call   # what is read once for the process is read here
    one = send(count, &screen)
    (2..4).each(&make)
    assert_equal one, send(count, &screen)
  end

  # The nth student of the coach: a child whose parent pays.
  def student(n)
    parent = User.create!(email: "parent#{n}@example.sg", name: "Parent #{n}", roles: [ "student" ])
    learner = Learner.create!(name: "Child #{n}", birth_year: 2016)
    GuardianLink.create!(parent: parent, learner: learner)
    CoachStudent.create!(coach_profile: coach, payer: parent, learner: learner, joined_on: Date.new(2026, 9, 1))
    [ parent, learner ]
  end

  def lesson(parent, learner, starts_at, **attributes)
    Lesson.create!({ coach_profile: coach, sport: sports(:tennis), learner: learner, payer: parent, starts_at: starts_at, ends_at: starts_at + 1.hour,
                     status: "confirmed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24 }.merge(attributes))
  end

  # A weekly lesson of the student's on Wednesdays from 16 Dec, one after the other in the evening.
  def weekly(parent, learner, n)
    RecurringSeries.create!(coach_profile: coach, sport: sports(:tennis), learner: learner, payer: parent, weekday: 3, start_minute: (15 + n) * 60,
                            duration_minutes: 60, starts_on: "2026-12-16", status: "active", rate_cents: 8000)
  end

  # The lesson made for the series' week of that date.
  def made(series, date, **attributes)
    starts_at = date.in_time_zone + series.start_minute.minutes
    lesson(series.payer, series.learner, starts_at, recurring_series: series, series_usual_starts_at: starts_at, **attributes)
  end

  def held(lesson, status: "held", **attributes)
    card = PaymentCard.find_by(user: lesson.payer) || give_card(lesson.payer)
    CardPayment.create!(lesson: lesson, payer: lesson.payer, payment_card: card, status: status, amount_cents: 8000, held_at: now, **attributes)
  end

  test "the Students tab, with each payer's credit" do
    overview = -> { Coach::StudentsOverview.new(coach, now: now).call }
    assert_no_growth(overview) do |n|
      parent, learner = student(n)
      lesson(parent, learner, now + n.days)
      CreditBatch.create!(payer: parent, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 60 * n,
                          added_at: now, expires_on: Date.new(2027, 6, 1))
    end
    assert_equal [ 1, 2, 3, 4 ].map { "Parent has #{_1} h of tennis credit left, expires 1 Jun 2027" },
                 overview.call[:students].sort_by { _1[:name] }.flat_map { |row| row[:credit].map { _1[:line] } }
  end

  # A package of 2 or 10 hours the student bought, renewing by itself or not, and its credit.
  def bought(parent, package, auto_renew:)
    purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: parent, hours: package.hours,
                                       price_cents: package.price_cents, expiry_weeks: 52, payout: "per_lesson", auto_renew: auto_renew, status: "paid")
    CreditBatch.create!(payer: parent, coach_profile: coach, sport: sports(:tennis), source: "package", package_purchase: purchase,
                        minutes: package.hours * 60, added_at: now, expires_on: Date.new(2027, 12, 1))
  end

  def package(hours) = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: hours, price_cents: hours * 8000)

  test "the students whose package is about to finish, with others whose package renews by itself" do
    short, long = package(2), package(10)
    finishing = -> { Coach::StudentsToContact.new(coach, now: now).finishing_packages }
    with_payments do
      assert_no_growth(finishing, count: :uncached_queries) do |n|
        parent, learner = student(n)
        bought(parent, short, auto_renew: false)
        lesson(parent, learner, now + n.days)   # takes an hour of it
        other, = student(n + 10)
        give_card(other)
        bought(other, long, auto_renew: true)
      end
      assert_equal (1..4).map { "Parent #{_1}" }, finishing.call.map { _1.payer.name }.sort
    end
  end

  test "lesson cards that finish a package, each student's own" do
    short = package(2)
    cards = -> { Coach::LessonCredit.for(Lesson.where(coach_profile: coach).includes(:payer, :coach_profile).order(:starts_at).to_a, now: now) }
    with_payments do
      assert_no_growth(cards, count: :uncached_queries) do |n|
        parent, learner = student(n)
        bought(parent, short, auto_renew: false)
        [ 0, 1 ].each { lesson(parent, learner, now + n.days + _1.hours) }   # each takes an hour of it
      end
      assert_equal [ [ "First lesson of Parent's 2-hour package", "A good time to offer Parent the next package" ],
                     [ "Last lesson of Parent's 2-hour package", "A good time to offer Parent the next package" ] ],
                   cards.call.values.map { _1.values_at(:line, :offer_line) }.uniq
    end
  end

  test "the coach's requests, with bookings paid by package and reports about classes" do
    long = package(10)
    requests = -> { Coach::Requests.new(coach).call(now: now) }
    assert_no_growth(requests) do |n|
      parent, learner = student(n)
      bought(parent, long, auto_renew: false)
      lesson(parent, learner, now + n.days, status: "waiting_for_coach")   # holds an hour of it
      parent, learner = student(n + 10)
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), location_name: "Kallang Tennis Centre", capacity: 6,
                                       rates: { "1" => 9000 }, starts_at: now - n.minutes - 1.hour, ends_at: now - n.minutes)
      place = GroupClassPlace.create!(group_class: group_class, learner: learner, payer: parent)
      NoShowReport.create!(group_class_place: place, reported_by: coach.user, reported_at: now - 1.hour)
    end
    page = requests.call
    assert_equal [ "First lesson of Parent's 10-hour package" ] * 4, page[:requests].map { _1.dig(:lesson, :credit, :line) }
    assert_equal 4, page[:class_no_show_reports].size
  end

  test "hiding a group class from students" do
    group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), location_name: "Kallang Tennis Centre", capacity: 6,
                                     rates: { "1" => 9000, "2" => 6000 }, starts_at: t("2026-12-17 18:00"), ends_at: t("2026-12-17 19:00"))
    screen = -> { GroupClasses::Hiding.new(group_class, now: now).students }
    assert_no_growth(screen) do |n|
      parent, learner = student(n)
      GroupClassPlace.create!(group_class: group_class, learner: learner, payer: parent, status: "confirmed") if n.even?
      # A brother of the one with a place, with the same parent.
      GuardianLink.create!(parent: User.find_by!(name: "Parent 2"), learner: learner) if n == 3
    end
    assert_equal [ nil, "Has a place in it", "Someone in the family has a place in it", "Has a place in it" ], screen.call.map { _1[:why_not] }
  end

  test "the holiday review, with one-off lessons on a card, weekly lessons and calendars" do
    review = -> { Coach::HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 20), now: now).call }
    with_payments do
      assert_no_growth(review) do |n|
        parent, learner = student(n)
        held(lesson(parent, learner, t("2026-12-14 08:00") + n.hours))
        lesson(parent, learner, t("2027-01-04 08:00") + n.days)
        weekly(*student(n + 10), n)
        made(weekly(*student(n + 20), n + 4), Date.new(2026, 12, 16))
      end
      page = review.call
      assert_equal 12, page[:lessons].size
      assert_equal [ "Parent isn't charged. The S$80 hold on the card is released." ] * 4, page[:lessons].first(4).map { _1[:outcome].first }
      assert_equal (1..4).map { "Child's lessons carry on #{Copy.day(Date.new(2027, 1, 4) + _1)}." }, page[:students].first(4).map { _1[:line] }
      assert_equal [ "Lessons resume Wed 23 Dec." ], page[:students].last(8).map { _1[:line].sub(/\A.* lessons resume/, "Lessons resume") }.uniq
    end
  end

  test "the weeks of weekly lessons ahead, with some made and some cancelled for a student's holiday" do
    ahead = -> { Coach::WeeksAhead.new(coach, range: now..t("2027-01-10 00:00")).then { [ _1.to_come, _1.away ] } }
    assert_no_growth(ahead) do |n|
      parent, learner = student(n)
      series = weekly(parent, learner, n)
      made(series, Date.new(2026, 12, 16))
      missed = made(series, Date.new(2026, 12, 23), status: "cancelled")
      Cancellation.create!(lesson: missed, reason: "student_holiday", inside_window: false, cancelled_by: parent, cancelled_at: now)
    end
    to_come, away = ahead.call
    assert_equal [ 8, 4 ], [ to_come.size, away.size ]
    assert_equal [ Date.new(2026, 12, 23) ], away.map { _1.starts_at.to_date }.uniq
  end

  # Without the query cache: which reads it answers depends on the order the rows happen to come in.
  def uncached_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) }
    ActiveRecord::Base.uncached { ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block) }
    count
  end

  # A coach in Find a coach with four classes: the parent's child is in the first and in line for the second, the
  # third is hidden from them, and the last runs every week. The parent has the coach as a favourite.
  def coach_with_classes(n, parent, child)
    coach = make_coach("Coach #{n}", tags: %w[kid_friendly], place: :kallang, verified: true)
    give_points(coach, 1)
    Favourite.create!(user: parent, coach_profile: coach)
    one_off, full, hidden = { "Clinic" => 1, "Full" => 2, "Hidden" => 3 }.map { |title, days| make_class(coach, "#{title} #{n}", days: days) }
    put_class_at(one_off, :farrer)
    other = User.create!(email: "other#{n}@example.sg", name: "Other #{n}", roles: [ "student" ])
    learners = 2.times.map { Learner.create!(name: "Other #{n} #{_1}", birth_year: 2015) }
    GroupClassPlace.create!(group_class: one_off, learner: child, payer: parent)
    learners.each { GroupClassPlace.create!(group_class: full, learner: _1, payer: other) }
    GroupClassWait.create!(group_class: full, learner: child, payer: parent)
    GroupClassHiding.create!(group_class: hidden, learner: child)
    make_class(coach, "Weekly #{n}", days: 4, repeats: true)
    series = coach.group_class_series.sole
    GroupClassMember.create!(group_class_series: series, learner: learners.first, payer: other)
    # Someone who only wants to be told, with places left.
    GroupClassWait.create!(group_class: series.group_classes.order(:starts_at).first, learner: learners.last, payer: other, way: "tell")
  end

  test "Find a coach, signed in and out, with coaches, favourites and classes" do
    parent, child = student(1)
    signed_in = -> { Student::App::FindCoach.new(parent, sport: nil, tags: [], area: "bishan", page: 1, now: now).call }
    signed_out = -> { Explore::Classes.call(nil, area: "bishan", now: now) }
    coach_with_classes(1, parent, child)
    [ signed_in, signed_out ].each(&:call)   # what is read once for the process is read here
    one = [ signed_in, signed_out ].map { uncached_queries(&_1) }
    (2..4).each { coach_with_classes(_1, parent, child) }
    assert_equal one, [ signed_in, signed_out ].map { uncached_queries(&_1) }

    page = signed_in.call
    assert_equal [ 4, 4, 12, 16 ], [ page[:coaches].size, page[:favourites].size, page[:classes].size, signed_out.call.size ]
    assert_equal({ "Your place is booked" => 4, "Child 1 is on the waiting list" => 4, "1 of 2 places left" => 4 }, page[:classes].map { _1[:places_line] }.tally)
  end

  test "what a coach is asked to answer and a parent's next reminder, in the admin panel" do
    parent, = student(0)
    screen = lambda do
      [ Admin::PhoneNotices.waiting(coach.user, now: now), Admin::PhoneNotices.next_lesson_reminder(parent, now: now) ]
    end
    assert_no_growth(screen) do |n|
      child = Learner.create!(name: "Child 0#{n}", birth_year: 2016)
      GuardianLink.create!(parent: parent, learner: child)
      lesson(parent, child, now + 2.days + n.hours)
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), location_name: "Kallang Tennis Centre", capacity: 6,
                                       rates: { "1" => 9000 }, starts_at: now + 3.days + n.hours, ends_at: now + 3.days + n.hours + 30.minutes)
      GroupClassPlace.create!(group_class: group_class, learner: child, payer: parent)
      lesson(parent, child, now + 4.days + n.hours, status: "waiting_for_coach")
      StudentWeatherReport.create!(lesson: lesson(parent, child, now + n.hours), reported_by: parent, reported_at: now)
    end
    waiting, reminder = screen.call
    assert_equal (1..4).map { "Booking request for Child 0#{_1}'s lesson on #{Copy.day_time(now + 4.days + _1.hours)}" },
                 waiting.map(&:label).grep(/Booking/)
    assert_equal "Child 01's lesson", reminder.label[/\A.*?lesson/]
  end

  test "a student's page in the admin panel, with money given back" do
    parent, learner = student(1)
    lines = -> { Admin::Students::Page.new(parent, now: now).then { |page| page.past.map { page.paid_line(_1) } } }
    assert_no_growth(lines) do |n|
      payment = held(lesson(parent, learner, now - n.days, status: "completed"), status: "charged", charged_cents: 8000, settled_at: now)
      CardRefund.create!(card_payment: payment, amount_cents: n * 1000, status: "sent")
    end
    assert_equal (1..4).map { "S$80 charged, S$#{_1 * 10} being sent back" }, lines.call
  end

  test "the income statement, with lessons and classes paid by card, some with money nobody earned" do
    paid = lambda do |payment, n, **about|
      LeftOverPayment.create!(card_payment: payment, amount_cents: 1000, why: "longer") if n.even?
      CoachEarning.create!(coach_profile: coach, amount_cents: 5000, source: about.key?(:lesson) ? "lesson_charge" : "class_charge", earned_at: now - n.days, **about)
    end
    statement = -> { Coach::IncomeStatement.new(coach, now: now).call }
    assert_no_growth(statement) do |n|
      parent, learner = student(n)
      taught = lesson(parent, learner, now - n.days, status: "completed")
      paid.call(held(taught, status: "charged", charged_cents: 8000, settled_at: now), n, lesson: taught)
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), location_name: "Kallang Tennis Centre", capacity: 6,
                                       rates: { "1" => 9000 }, starts_at: now - n.days - 3.hours, ends_at: now - n.days - 2.hours)
      place = GroupClassPlace.create!(group_class: group_class, learner: learner, payer: parent)
      payment = CardPayment.create!(group_class_place: place, payer: parent, payment_card: PaymentCard.find_by(user: parent), status: "charged",
                                    amount_cents: 9000, charged_cents: 9000, held_at: now, settled_at: now)
      CardRefund.create!(card_payment: payment, amount_cents: 500, status: "done") if n.odd?   # what the class didn't cost
      paid.call(payment, n, group_class_place: place)
    end
    assert_equal "S$630", statement.call[:paid]   # four times S$80 and S$90, less S$10 of two of each and S$5 of the other two classes
  end

  # What the minute's and the 5 minutes' jobs ask stays quick however many notices were sent and rows were moved: the
  # database can find the rows by an index. It chooses by what the tables hold, so they get a thousand old rows each:
  # on an empty table any index is as good as another, and which one it took was chance.
  test "the checks that run every few minutes have an index to go by" do
    asked = []
    note = ->(*, payload) { asked << [ payload[:sql], payload[:binds] ] if payload[:sql].match?(/FROM "(notifications|v1_imports)"/) }
    ActiveSupport::Notifications.subscribed(note, "sql.active_record") do
      Emails::Missed.new(now: now).call
      users(:marcus).moved_from_v1?
    end
    assert_equal 2, asked.size

    database = ActiveRecord::Base.connection
    database.execute(<<~SQL)
      INSERT INTO notifications (user_id, kind, created_at, updated_at)
        SELECT '#{users(:marcus).id}', 'request_lapsed', at, at FROM generate_series(1, 1000) AS n, LATERAL (SELECT timestamp '2026-12-01' - n * interval '1 day' AS at) AS past;
      INSERT INTO v1_imports (v1_table, v1_id, v2_table, v2_id, created_at)
        SELECT 'users', gen_random_uuid(), 'users', gen_random_uuid(), timestamp '2026-12-01' FROM generate_series(1, 1000);
      ANALYZE notifications, v1_imports;
    SQL
    plans = asked.map { |sql, binds| database.select_values("EXPLAIN #{sql}", "EXPLAIN", binds).join("\n") }
    assert_match "index_notifications_on_created_at", plans.first
    assert_match "index_v1_imports_on_v2_table_and_v2_id", plans.last
  end
end
