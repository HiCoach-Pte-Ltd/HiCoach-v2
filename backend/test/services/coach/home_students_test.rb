require "test_helper"

class Coach::HomeStudentsTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def students(at: now, for_coach: coach) = Coach::HomeStudents.new(for_coach, now: at).call

  # An S$80 lesson pays the coach S$76.12 after HiCoach's fee.
  LESSON = 7_612

  def earn(lesson, cents: LESSON, at: now - 1.hour, for_coach: coach)
    CoachEarning.create!(coach_profile: for_coach, lesson: lesson, amount_cents: cents, source: "lesson_charge", earned_at: at)
  end

  def past_lesson(learner, starts_at, **attributes)
    create_confirmed(learner: learner, starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour, status: "completed", **attributes)
  end

  # The sample December: Alex and Priya 4 lessons each, Chloe, James Wong (his late cancellation
  # included) and Marcus 3, Ravi Nair and Sarah Chen 2. The top five are kept; Ravi and Sarah are not.
  test "the sample Saturday: December's top five by what the coach earned from each, no lines" do
    assert_equal({ heading: "Top by earnings in December",
                   top: [ { name: "Alex Tan", earned_cents: 4 * LESSON },
                          { name: "Priya Lim", earned_cents: 4 * LESSON },
                          { name: "Chloe", earned_cents: 3 * LESSON },
                          { name: "James Wong", earned_cents: 3 * LESSON },
                          { name: "Marcus Tan", earned_cents: 3 * LESSON } ],
                   lines: [] }, students)
  end

  test "the same amount ranks by name" do
    earn(lessons(:nov_7_ninety_minutes))
    assert_equal [ "Alex Tan", "Marcus Tan", "Priya Lim", "Chloe", "James Wong" ], students[:top].map { _1[:name] }
  end

  test "a late cancellation that was charged counts for its student" do
    2.times { earn(lessons(:james_wong_cancelled)) }
    assert_equal({ name: "James Wong", earned_cents: 5 * LESSON }, students[:top].first)
  end

  test "money with no lesson and no package is in nobody's total" do
    CoachEarning.create!(coach_profile: coach, amount_cents: 70_000, source: "package_upfront", earned_at: now - 1.hour)
    assert_equal [ 4 * LESSON, 4 * LESSON, 3 * LESSON, 3 * LESSON, 3 * LESSON ], students[:top].map { _1[:earned_cents] }
  end

  # A package of 10 hours for S$955, paid upfront an hour ago: S$915.12 after the fee, in the
  # wallet at once.
  def buy_upfront(payer, sent_to: nil)
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "upfront")
    link = PackageLink.create!(coach_profile: coach, package: package, payer: (payer if sent_to), learner: sent_to)
    purchase = PackagePurchase.create!(package: package, package_link: link, coach_profile: coach, sport: sports(:tennis), payer: payer,
                                       hours: 10, price_cents: 95_500, expiry_weeks: 52, payout: "upfront")
    Packages::Buy.grant(purchase, charged_cents: 95_500, now: now - 1.hour)
  end

  test "a package paid upfront counts for the student it was sent to" do
    buy_upfront(users(:lisa), sent_to: learners(:chloe))
    assert_equal({ name: "Chloe", earned_cents: 3 * LESSON + 91_512 }, students[:top].first)
  end

  test "a package sent to a new student counts once that login has a student with the coach" do
    buy_upfront(users(:sarah_koh))
    assert_equal [ "Alex Tan", "Priya Lim", "Chloe", "James Wong", "Marcus Tan" ], students[:top].map { _1[:name] }

    CoachStudent.create!(coach_profile: coach, payer: users(:sarah_koh), learner: learners(:sarah_koh), joined_on: Date.new(2026, 12, 12))
    assert_equal({ name: "Sarah Koh", earned_cents: 91_512 }, students[:top].first)
  end

  # A package of `hours` the login bought from the coach, with payments off: credit and no money.
  def buy_free(payer, hours)
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: hours, price_cents: hours * 8_000)
    purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: payer, hours: hours,
                                       price_cents: hours * 8_000, expiry_weeks: 52, payout: "per_lesson")
    Packages::Buy.grant(purchase, charged_cents: 0, now: t("2026-12-01 10:00"))
  end

  test "a package with 2 hours or less left to book is about to finish, until its last hour is used" do
    travel_to now
    buy_free(users(:sarah_koh), 3)
    assert_equal [], students[:lines]

    booked = [ create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00")) ]
    assert_equal [ "1 package about to finish" ], students[:lines]

    booked += [ 21, 22 ].map { create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-#{_1} 10:00"), ends_at: t("2026-12-#{_1} 11:00")) }
    assert_equal [ "1 package about to finish" ], students[:lines], "every hour is booked, none of them taught yet"

    buy_free(users(:lisa), 2)
    assert_equal [ "2 packages about to finish" ], students[:lines]

    booked.each { _1.update!(status: "completed") }
    assert_equal [ "1 package about to finish" ], students[:lines], "Sarah's is finished"
  end

  test "a package that has expired, and credit that was never bought, are not packages about to finish" do
    travel_to now
    buy_free(users(:sarah_koh), 2)
    CreditBatch.where(payer: users(:sarah_koh)).update_all(expires_on: Date.new(2026, 12, 11))
    give_credit(users(:lisa), 60, source: "weather")
    give_credit(users(:lisa), 60)
    assert_equal [], students[:lines]
  end

  test "only this calendar month counts, by Singapore time" do
    earn(lessons(:chloe_jan_2), at: t("2027-01-01 00:10"))
    earn(lessons(:marcus_today), cents: 900, at: t("2026-12-31 23:50"))
    january = students(at: t("2027-01-01 00:30"))
    assert_equal "Top by earnings in January", january[:heading]
    assert_equal [ { name: "Chloe", earned_cents: LESSON } ], january[:top]
  end

  test "a student whose month adds up to nothing or less is left out" do
    earn(lessons(:chloe_jan_2), at: t("2027-01-02 12:00"))
    earn(lessons(:marcus_today), cents: -500, at: t("2027-01-02 12:00"))
    earn(lessons(:priya_done), cents: 0, at: t("2027-01-02 12:00"))
    assert_equal [ "Chloe" ], students(at: t("2027-01-02 12:30"))[:top].map { _1[:name] }
  end

  test "another coach's earnings and students are not this coach's" do
    earn(lessons(:mei_nina_completed), cents: 99_999, for_coach: coach_profiles(:mei))
    assert_equal [ "Alex Tan", "Priya Lim", "Chloe", "James Wong", "Marcus Tan" ], students[:top].map { _1[:name] }
    assert_equal [ { name: "Nina Park", earned_cents: 99_999 } ], students(for_coach: coach_profiles(:mei))[:top]
  end

  test "there is no card when there is nothing to show" do
    assert_nil students(for_coach: coach_profiles(:new_coach))
    assert_nil students(at: t("2027-01-01 00:30")), "a new month with nothing earned yet"
  end

  test "a student whose last lesson was more than 30 days ago, with nothing booked, gets a line" do
    past_lesson(:sarah_koh, "2026-11-01 10:00")
    assert_equal [ "1 student hasn't booked in 30 days" ], students[:lines]
    past_lesson(:nina, "2026-10-20 10:00")
    assert_equal [ "2 students haven't booked in 30 days" ], students[:lines]
  end

  test "exactly 30 days ago is not yet more than 30 days" do
    lesson = past_lesson(:sarah_koh, "2026-11-12 08:45")
    assert_equal [], students[:lines]
    lesson.update!(starts_at: t("2026-11-12 08:44"), ends_at: t("2026-11-12 09:44"))
    assert_equal [ "1 student hasn't booked in 30 days" ], students[:lines]
  end

  test "a lesson ahead or a request waiting means the student is booking" do
    past_lesson(:sarah_koh, "2026-11-01 10:00")
    past_lesson(:nina, "2026-11-01 11:00")
    create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
    create_request(learner: :nina, starts_at: t("2026-12-21 10:00"), ends_at: t("2026-12-21 11:00"))
    assert_equal [], students[:lines]
  end

  test "a cancelled or declined lesson is not a booking" do
    past_lesson(:sarah_koh, "2026-11-01 10:00")
    past_lesson(:nina, "2026-11-01 11:00")
    create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"), status: "cancelled")
    create_confirmed(learner: :nina, starts_at: t("2026-12-21 10:00"), ends_at: t("2026-12-21 11:00"), status: "declined")
    assert_equal [ "2 students haven't booked in 30 days" ], students[:lines]
  end

  test "someone who only ever asked, and never had a lesson, is not the coach's student yet" do
    create_request(learner: :sarah_koh, starts_at: t("2026-11-01 10:00"), ends_at: t("2026-11-01 11:00"), created_at: t("2026-10-30 09:00"))
    assert_equal [], students[:lines]
  end

  test "with nothing earned this month the card still carries the line" do
    card = students(at: t("2027-02-04 12:00"))
    assert_equal [], card[:top]
    assert_equal 1, card[:lines].size
    assert_match(/\A\d+ students haven't booked in 30 days\z/, card[:lines].first)
  end

  test "a student who comes to group classes is quiet only once those are 30 days ago too" do
    quiet = -> { Coach::StudentsToContact.new(coach, now: now).quiet_learner_ids }
    ethan = Learner.create!(name: "Ethan", birth_year: 2019)
    Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: ethan, payer: users(:lisa), starts_at: t("2026-10-01 16:00"),
                   ends_at: t("2026-10-01 17:00"), status: "completed", created_via: "student_booking", rate_cents: 8000,
                   cancellation_window_hours: 24, reserved_credit_minutes: 0)
    assert_includes quiet.(), ethan.id

    group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-05 08:00"), ends_at: t("2026-12-05 09:30"),
                                     location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2, title: "Beginners' clinic",
                                     rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
    GroupClassPlace.create!(group_class: group_class, learner: ethan, payer: users(:lisa))
    assert_not_includes quiet.(), ethan.id

    group_class.update!(starts_at: t("2026-11-02 08:00"), ends_at: t("2026-11-02 09:30"))
    row = Coach::StudentsToContact.new(coach, now: now).call.find { _1[:learner_id] == ethan.id }
    assert_equal "Last lesson 2 Nov", row&.fetch(:line)
  end
end
