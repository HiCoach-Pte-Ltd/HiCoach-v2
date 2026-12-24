require "test_helper"

# A student starts a class (spec, "A student starts a class", Joshua, 8 and 11 Dec 2026). Sat 12 Dec 2026,
# 8:45 am: Daniel teaches tennis at S$80 an hour for one, S$60 each for two, S$50 each for three and S$55
# each for four, and adds S$30 for a place 5 km from his home. Marcus asks for a class of up to 4 on Wed 16
# Dec, 7:00 to 8:00 am, 7.2 km away. Free cancellation ends 24 hours before.
class GroupClasses::StartedByStudentTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  KALLANG = "ChIJkallang01".freeze

  def now = t("2026-12-12 08:45")
  # An hour before the class.
  def late = t("2026-12-16 06:00")
  def coach = coach_profiles(:daniel)
  def marcus = learners(:marcus)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000, class_rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    coach.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd", trips_start_place: home,
                  cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    %i[marcus priya sarah_koh].each { give_card(users(_1)) }
  end

  def book(size: 4, at: "2026-12-16 07:00", **options)
    with_places do
      with_trips do
        # The ticket is good for an hour, so it is made at the sample time too.
        travel_to(now) do
          ticket = Places::Ticket.for(Places::Suggestion.new(google_place_id: KALLANG, name: "Kallang Tennis Centre", address: nil))
          Requests::Book.new(users(:marcus), coach, times: [ t(at) ], now: now, class_size: size.to_s, place_ticket: ticket,
                                                    place_charge_cents: 3000, court_booker: "student", note: "My friends are beginners", **options).call
        end
      end
    end
  end

  # Marcus's class, once Daniel has accepted.
  def start_class(**options)
    lesson = book(**options).lessons.sole
    travel_to(now) { Requests::AcceptBooking.new(coach, lesson, now: now).call }
    lesson.reload.group_class
  end

  def start_weekly
    request = book(repeat: "1").series.sole
    travel_to(now) { Requests::AcceptSeries.new(coach, request, now: now).call }
    request.reload.group_class_series
  end

  def join(group_class, *users, **options)
    users.each { |user| travel_to(now) { GroupClasses::Join.new(group_class, users(user), now: now, myself: true, **options).call } }
  end

  def leave(group_class, user, at:, scope: "this_class")
    travel_to(at) { GroupClasses::Leave.new(group_class, users(user), learner_id: learners(user).id, scope: scope, now: at).call }
  end

  def run_job(at) = travel_to(at) { ClassPaymentsJob.perform_now }
  def told(user, kind) = Notification.where(user: users(user), kind: kind)
  def refusal(&) = assert_raises(Requests::Refused, &).code

  def charged(group_class)
    group_class.places.reload.includes(:learner, :card_payments).to_h { |place| [ place.learner.name, place.card_payments.sum { _1.charged_cents.to_i } ] }
  end

  # What Marcus, who has no phone, is emailed when the block runs after the coach's answer and before the email leaves.
  def emailed(made)
    yield made
    travel_to(now) { perform_enqueued_jobs(only: SendEmailJob) }
    ActionMailer::Base.deliveries.select { _1.to == [ users(:marcus).email ] }.map(&:subject)
  end

  def cancel(group_class, scope)
    travel_to(now) { GroupClasses::Cancel.new(coach, group_class, scope: scope, reason: "other", now: now).call }
  end

  test "an accepted class is emailed as booked (Q27)" do
    assert_equal [ "Your class is booked" ], emailed(start_class) { nil }
  end

  test "an accepted class isn't emailed as booked once the coach has cancelled it (Q27)" do
    assert_equal [ "Tennis group class is cancelled on Wed 16 Dec" ], emailed(start_class) { cancel(_1, "this_class") }
  end

  test "an accepted class isn't emailed as booked once Marcus has left it (Q27)" do
    assert_empty emailed(start_class) { leave(_1, :marcus, at: now) }
  end

  test "an accepted weekly class is emailed as booked, also when only its first week is off by then (Q27)" do
    said = emailed(start_weekly) { |series| cancel(series.group_classes.order(:starts_at).first, "this_class") }
    assert_equal [ "Tennis group class is cancelled on Wed 16 Dec", "Your weekly class is booked" ], said.sort
  end

  test "an accepted weekly class isn't emailed as booked once all of it is cancelled (Q27)" do
    said = emailed(start_weekly) { |series| cancel(series.group_classes.order(:starts_at).first, "all_later") }
    assert_equal 1, said.size
    assert_match(/cancelled/, said.sole)
  end

  test "asking keeps the coach's rates up to the size asked for, and the coach sees what it would be" do
    lesson = book(size: 3).lessons.sole
    assert_equal [ "waiting_for_coach", { "1" => 8000, "2" => 6000, "3" => 5000 }, 8000 ], [ lesson.status, lesson.class_rates, lesson.rate_cents ]
    entry = Coach::Requests.new(coach).call(now: now)[:requests].find { _1[:id] == lesson.id }
    assert_equal [ "Group class of up to 3 students. Once you accept, Marcus shares its link, and whoever opens it can join without asking you.",
                   "Each student pays S$110 with 1 in the class, S$75 with 2 or S$60 with 3. " \
                   "That includes your S$30 distance charge, split among the students.",
                   "You earn S$105.04 with 1 student, and S$170.52 with 3." ], entry[:class_lines]
    assert_nil entry[:lesson][:money]
  end

  test "a size the coach has no rate for, and a class with no place, are refused" do
    assert_equal "book_class_size", refusal { book(size: 5) }
    assert_equal "book_class_size", refusal { book(size: 1) }
    assert_equal "book_class_place", refusal { book(place_ticket: nil) }
    coach.coach_sports.update_all(class_rates: {})
    assert_equal "book_class_size", refusal { book(size: 2) }
    assert_empty Lesson.where(payer: users(:marcus), status: "waiting_for_coach")
  end

  test "a lesson asked for without a size is a lesson, at its own price" do
    lesson = book(size: "").lessons.sole
    assert_not lesson.for_class?
    assert_equal 11_000, Lessons::Payment.new(lesson, now: now).card_cents
    assert_empty Coach::Requests.new(coach).call(now: now)[:requests].find { _1[:id] == lesson.id }[:class_lines]
  end

  test "Daniel accepts: the class is made with Marcus in it, for people with the link only, and a friend joins" do
    made = start_class(title: "Match play")
    assert_equal "Match play", made.title
    assert_equal [ "open", 4, 1, t("2026-12-16 07:00"), t("2026-12-16 08:00"), "Kallang Tennis Centre", marcus, 3000, false ],
                 [ made.status, made.capacity, made.min_students, made.starts_at, made.ends_at, made.location_name, made.started_by,
                   made.surcharge_cents, made.listed? ]
    assert_equal [ [ marcus, "confirmed" ] ], made.places.map { [ _1.learner, _1.status ] }
    assert_equal "class_made", made.asked_for.status
    assert_equal made.id, told(:marcus, "booking_accepted").sole.data["group_class_id"]
    assert_empty Coach::Requests.waiting_bookings(coach).where(payer: users(:marcus))

    join(made, :priya)
    assert_equal [ "Marcus Tan", "Priya Lim" ], made.places.reload.confirmed.map { _1.learner.name }.sort
    lines = GroupClasses::Details.call(made.reload, now: now)[:lines]
    [ "Marcus started this class. If Marcus cancels it, it's cancelled for everyone.", "Marcus books the court.",
      "The prices include your S$30 distance charge, split among the students.", "Marcus's note: My friends are beginners" ]
      .each { assert_includes lines, _1 }
  end

  test "the most a place can cost is held when Marcus asks, becomes the hold for the place, and the distance is split" do
    with_payments do |fake|
      made = start_class
      hold = CardPayment.sole
      assert_equal [ 11_000, "held", nil, made.places.sole ], [ hold.amount_cents, hold.status, hold.lesson, hold.group_class_place ]
      join(made, :priya)
      run_job(now)
      assert_equal 2, CardPayment.count, "no second hold for Marcus"
      assert_empty fake.released

      run_job(t("2026-12-16 08:00"))
      assert_equal({ "Marcus Tan" => 7500, "Priya Lim" => 7500 }, charged(made))
    end
  end

  test "while it waits, Marcus's page says class, not lesson" do
    with_payments do
      page = Student::LessonPage.new(book.lessons.sole, users(:marcus), now: now)
      assert_equal "Tennis group class with Daniel", page.about
      assert_includes page.intro, "S$110 is held on your card, not taken. It is let go if the class isn't booked."
    end
  end

  test "with nobody else in it, Marcus pays the one-student rate and the whole distance charge" do
    with_payments do
      made = start_class
      run_job(t("2026-12-15 20:00"))
      run_job(t("2026-12-16 08:00"))
      assert_equal "open", made.reload.status
      assert_equal({ "Marcus Tan" => 11_000 }, charged(made))
    end
  end

  test "a distance charge that doesn't split evenly is rounded up to the cent for each of the three" do
    coach.update!(surcharge_tiers: [ { "km" => 5, "cents" => 1000 } ])
    with_payments do
      made = start_class(place_charge_cents: 1000)
      join(made, :priya, :sarah_koh)
      run_job(t("2026-12-16 08:00"))
      assert_equal({ "Marcus Tan" => 5334, "Priya Lim" => 5334, "Sarah Koh" => 5334 }, charged(made))
    end
  end

  test "a new fee that starts after Marcus asked isn't taken from the class Daniel makes of it" do
    with_payments do
      lesson = book.lessons.sole
      fee = lesson.fee
      Fee.create!(**Fees::FIRST, flat_cents: 2 * fee.flat_cents, starts_at: now + 1.hour)
      travel_to(now + 2.hours) { Requests::AcceptBooking.new(coach, lesson, now: now + 2.hours).call }
      assert_equal fee, lesson.reload.group_class.fee
    end
  end

  test "Marcus's lesson credit isn't kept for a class" do
    give_credit(users(:marcus), 120)
    assert_equal 0, book.lessons.sole.reload.reserved_credit_minutes
  end

  test "a bank that still wants to approve the hold is asked for the place once the class is made" do
    with_payments do |fake|
      fake.needs_action = true
      made = start_class
      assert_equal made.places.sole, CardPayment.sole.group_class_place
      run_job(now)
      assert_equal 1, told(:marcus, "class_needs_approval").count
      assert_equal "confirmed", made.places.sole.status
    end
  end

  test "Marcus cancels in time: the class is cancelled for everyone, Priya is told once, and nobody pays" do
    with_payments do |fake|
      made = start_class
      join(made, :priya)
      leave(made, :marcus, at: t("2026-12-14 10:00"))
      assert_equal [ "cancelled", "starter" ], made.reload.values_at(:status, :cancelled_reason)
      assert_equal [ "starter", [ "Priya Lim" ] ], told(:priya, "class_cancelled").sole.data.values_at("reason", "learner_names")
      assert_empty told(:marcus, "class_cancelled")
      assert_equal true, told(:daniel, "class_left").sole.data["for_everyone"]
      assert_equal users(:marcus), LessonEvent.find_by!(group_class: made, kind: "cancelled").user

      run_job(t("2026-12-14 10:05"))
      assert_equal 2, fake.released.size
      assert_equal({ "Marcus Tan" => 0, "Priya Lim" => 0 }, charged(made))
      assert_equal "Marcus, who started this class, cancelled it. Nobody was charged.",
                   GroupClasses::Details.call(made.reload, now: now)[:cancelled_line]
    end
  end

  test "Marcus cancels late: only he pays, at once, without the distance charge, and Priya pays nothing" do
    with_payments do |fake|
      made = start_class
      join(made, :priya)
      run_job(now)
      leave(made, :marcus, at: late)
      run_job(late)
      assert_equal({ "Marcus Tan" => 6000, "Priya Lim" => 0 }, charged(made))
      assert_equal [ 6000, true ], told(:marcus, "class_late_charge").sole.data.values_at("amount_cents", "for_everyone")
      assert_equal 1, fake.released.size
      assert_not_nil made.reload.settled_at
      assert_equal "Marcus, who started this class, cancelled it. It was late, so S$60 is charged for Marcus's place. Nobody else pays.",
                   GroupClasses::Details.call(made, now: late)[:cancelled_line]
    end
  end

  test "a late Marcus pays his share of the distance when Daniel charges it with no trip" do
    coach.update!(surcharge_when_no_trip: true)
    with_payments do
      made = start_class
      join(made, :priya)
      assert_equal 7500, GroupClasses::LateCancel.cost_cents(made.places.find_by!(learner: marcus), now: late)
    end
  end

  test "a friend who cancelled late pays nothing once Marcus cancels the class" do
    with_payments do
      made = start_class
      join(made, :priya, :sarah_koh)
      run_job(now)
      leave(made, :priya, at: late - 30.minutes)
      assert_equal 6000, made.places.find_by!(learner: learners(:priya)).late_charge_cents
      leave(made, :marcus, at: late)
      run_job(late)
      assert_equal({ "Marcus Tan" => 5000, "Priya Lim" => 0, "Sarah Koh" => 0 }, charged(made))
      assert_equal 1, told(:priya, "class_cancelled").count
    end
  end

  test "a friend leaving is only their own place" do
    made = start_class
    join(made, :priya)
    leave(made, :priya, at: t("2026-12-14 10:00"))
    assert_equal [ "open", [ marcus ] ], [ made.reload.status, made.places.confirmed.map(&:learner) ]
  end

  test "every week: Daniel accepts a weekly class, with Marcus in every week and the distance charge on each" do
    series = start_weekly
    assert_equal [ "active", 3, 420, 60, marcus, 4 ],
                 [ series.status, series.weekday, series.start_minute, series.duration_minutes, series.started_by, series.group_classes.count ]
    assert_equal [ [ marcus.id, 3000, 1 ] ], series.group_classes.map { [ _1.started_by_id, _1.surcharge_cents, _1.joined ] }.uniq
    assert_equal [ marcus ], series.members.confirmed.map(&:learner)
    assert_equal "class_made", series.asked_for.status
    assert_empty series.asked_for.lessons
    assert_equal series.group_classes.min_by(&:starts_at).id, told(:marcus, "series_accepted").sole.data["group_class_id"]
  end

  test "a weekly class a student asks for stops the week before one of the coach's weekly classes has its time" do
    request = book(repeat: "1").series.sole
    params = { starts_at: "2027-01-06T07:30:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang", capacity: 2,
               rates: [ { students: 1, hourly_rate_cents: 9000 }, { students: 2, hourly_rate_cents: 6000 } ] }
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
    Requests::AcceptSeries.new(coach, request, now: now).call
    made = request.reload.group_class_series
    assert_equal [ Date.new(2026, 12, 30), 3 ], [ made.ends_on, made.group_classes.count ]
  end

  test "just this class: one week is cancelled for everyone, and the others go on" do
    series = start_weekly
    first, *rest = series.group_classes.order(:starts_at)
    join(first, :priya)
    leave(first, :marcus, at: t("2026-12-14 10:00"))
    assert_equal [ "cancelled", "starter" ], first.reload.values_at(:status, :cancelled_reason)
    assert_equal [ [ "open", 2 ] ], rest.map { [ _1.reload.status, _1.joined ] }.uniq
    assert_equal "active", series.reload.status
    assert_equal false, told(:priya, "class_cancelled").sole.data["every_week"]
  end

  test "the entire series: every week is cancelled for everyone, told once, and no week is made again" do
    series = start_weekly
    first = series.group_classes.order(:starts_at).first
    join(first, :priya)
    leave(first, :marcus, at: t("2026-12-14 10:00"), scope: "every_week")
    assert_equal [ [ "cancelled", "starter" ] ], series.group_classes.map { _1.reload.values_at(:status, :cancelled_reason) }.uniq
    assert_equal "cancelled", series.reload.status
    assert_equal [ true, 4 ], told(:priya, "class_cancelled").sole.data.then { [ _1["every_week"], _1["starts_at"].size ] }
    assert_empty GroupClasses::ExtendWeekly.new(series, now: t("2026-12-30 00:05")).call
  end

  test "his holiday cancels the weeks in it for everyone, and no week is made in it" do
    series = start_weekly
    first, second, *rest = series.group_classes.order(:starts_at)
    join(first, :priya)
    StudentHolidays::Set.new(users(:marcus), learners: [ marcus ], starts_on: Date.new(2026, 12, 21), ends_on: Date.new(2026, 12, 25), now: now).call
    assert_equal %w[open cancelled open open], [ first, second, *rest ].map { _1.reload.status }

    StudentHolidays::Set.new(users(:marcus), learners: [ marcus ], starts_on: Date.new(2027, 1, 11), ends_on: Date.new(2027, 1, 15), now: now).call
    made = GroupClasses::ExtendWeekly.new(series, now: t("2026-12-30 00:05")).call
    assert_equal [ t("2027-01-20 07:00") ], made.map(&:starts_at)
  end
end
