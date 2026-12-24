require "test_helper"

class Coach::StudentsOverviewTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def overview = Coach::StudentsOverview.new(coach, now: now).call
  def row(learner) = overview[:students].find { _1[:learner_id] == learner.id }

  # A child of Lisa's with no lessons in the sample data, so every figure below is this test's own.
  def ethan = @ethan ||= Learner.create!(name: "Ethan", birth_year: 2019)

  def student(learner, payer, joined_on: Date.new(2026, 9, 1))
    CoachStudent.create!(coach_profile: coach, payer: payer, learner: learner, joined_on: joined_on)
  end

  def lesson(learner, starts_at, status: "completed", payer: users(:lisa))
    Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learner, payer: payer, starts_at: t(starts_at),
                   ends_at: t(starts_at) + 1.hour, status: status, created_via: "student_booking", rate_cents: 8000,
                   cancellation_window_hours: 24, reserved_credit_minutes: 0)
  end

  def earn(lesson, cents, source: "lesson_charge")
    CoachEarning.create!(coach_profile: coach, lesson: lesson, amount_cents: cents, source: source, earned_at: lesson.ends_at + 5.minutes)
  end

  def credit(payer, minutes, expires_on:, purchase: nil)
    CreditBatch.create!(payer: payer, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: minutes,
                        added_at: t("2026-11-01 10:00"), expires_on: expires_on, package_purchase: purchase)
  end

  test "one row per child, named with who pays" do
    student(ethan, users(:lisa))
    assert_equal({ name: "Ethan", learner_age: "7 this year", payer_line: "Lisa Moh pays", payer_first_name: "Lisa",
                   payer_id: users(:lisa).id },
                 row(ethan).slice(:name, :learner_age, :payer_line, :payer_first_name, :payer_id))
  end

  test "a cancelled lesson isn't one they were taught" do
    student(ethan, users(:lisa))
    lesson(ethan, "2026-12-08 10:00")
    lesson(ethan, "2026-12-09 10:00", status: "cancelled")
    assert_equal [ 1, "Tue 8 Dec" ], row(ethan).values_at(:lessons_taught, :last_lesson)
  end

  test "a student who pays for themself has no payer line" do
    student(learners(:priya), users(:priya))
    assert_nil row(learners(:priya))[:payer_line]
  end

  test "a group class they were in counts as a lesson, and one to come is their next" do
    student(ethan, users(:lisa))
    place = lambda do |starts_at, **attributes|
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour, capacity: 4,
                                       min_students: 2, location_name: "Kallang Tennis Centre", cancellation_window_hours: 24,
                                       rates: [ 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 6000 } }, **attributes)
      GroupClassPlace.create!(group_class: group_class, learner: ethan, payer: users(:lisa), status: "confirmed")
    end
    figures = -> { row(ethan).values_at(:lessons_taught, :last_lesson, :next_lesson) }
    place.("2026-12-08 10:00")
    place.("2026-12-09 10:00", status: "cancelled", cancelled_reason: "too_few")
    missed = place.("2026-12-10 10:00")
    NoShowReport.create!(group_class_place: missed, reported_by: users(:lisa), reported_at: t("2026-12-10 10:15"), status: "accepted")
    place.("2026-12-15 10:00")
    assert_equal [ 1, "Tue 8 Dec", "Tue 15 Dec, 10:00 am" ], figures.call

    lesson(ethan, "2026-12-11 10:00")
    lesson(ethan, "2026-12-14 10:00", status: "confirmed")
    assert_equal [ 2, "Fri 11 Dec", "Mon 14 Dec, 10:00 am" ], figures.call
  end

  test "counts only taught lessons and their last date" do
    student(ethan, users(:lisa))
    lesson(ethan, "2026-11-07 10:00")
    lesson(ethan, "2026-12-08 10:00")
    lesson(ethan, "2026-12-10 10:00", status: "cancelled")
    assert_equal({ lessons_taught: 2, last_lesson_on: "2026-12-08", last_lesson: "Tue 8 Dec", next_lesson: nil },
                 row(ethan).slice(:lessons_taught, :last_lesson_on, :last_lesson, :next_lesson))
  end

  test "a last lesson in another year says the year" do
    student(ethan, users(:lisa))
    lesson(ethan, "2025-11-04 10:00")
    assert_equal "Tue 4 Nov 2025", row(ethan)[:last_lesson]
  end

  test "a student with nothing taught shows the next lesson" do
    student(ethan, users(:lisa))
    lesson(ethan, "2026-12-05 10:00", status: "cancelled")
    lesson(ethan, "2026-12-19 10:00", status: "confirmed")
    assert_equal({ lessons_taught: 0, last_lesson: nil, last_lesson_on: nil, next_lesson: "Sat 19 Dec, 10:00 am" },
                 row(ethan).slice(:lessons_taught, :last_lesson, :last_lesson_on, :next_lesson))
  end

  # Issue #263: Thu 17 Dec was booked, and the card showed no next lesson.
  test "a student with lessons taught shows the next lesson too, the earliest still to come" do
    student(ethan, users(:lisa))
    lesson(ethan, "2026-12-08 10:00")
    lesson(ethan, "2026-12-27 21:00", status: "confirmed")
    lesson(ethan, "2026-12-19 10:00", status: "waiting_for_coach")
    assert_equal [ 1, "Sat 19 Dec, 10:00 am" ], row(ethan).values_at(:lessons_taught, :next_lesson)
  end

  test "a student whose lessons were all cancelled has no next lesson either" do
    student(ethan, users(:lisa))
    lesson(ethan, "2026-12-19 10:00", status: "cancelled")
    assert_nil row(ethan)[:next_lesson]
  end

  test "a child with two paying parents is one row" do
    student(ethan, users(:lisa))
    student(ethan, users(:marcus))
    earn(lesson(ethan, "2026-11-07 10:00"), 7_628)
    earn(lesson(ethan, "2026-12-05 10:00", payer: users(:marcus)), 7_628)
    rows = overview[:students].select { _1[:learner_id] == ethan.id }
    assert_equal 1, rows.size
    assert_equal({ lessons_taught: 2, earned_cents: 15_256, payer_id: users(:marcus).id, payer_line: "Lisa Moh and Marcus Tan pay" },
                 rows.first.slice(:lessons_taught, :earned_cents, :payer_id, :payer_line))
  end

  test "a parent who closed their account isn't named as one who pays while the other is here" do
    student(ethan, users(:lisa))
    student(ethan, users(:marcus))
    users(:marcus).update_columns(closed_at: Time.current)
    assert_equal({ payer_line: "Lisa Moh pays", shut_line: nil }, row(ethan).slice(:payer_line, :shut_line))
    users(:lisa).update_columns(closed_at: Time.current)
    assert_equal "Lisa Moh and Marcus Tan pay", row(ethan)[:payer_line]
  end

  test "earned is after the fee, all time, and a chargeback takes its amount off" do
    student(ethan, users(:lisa))
    first = lesson(ethan, "2026-10-03 10:00")
    earn(first, 7_628)
    earn(lesson(ethan, "2026-12-05 10:00"), 7_628)
    assert_equal [ 15_256, "S$152.56" ], row(ethan).values_at(:earned_cents, :earned)
    earn(first, -8_000, source: "chargeback")
    assert_equal [ 7_256, "S$72.56" ], row(ethan).values_at(:earned_cents, :earned)
  end

  test "nothing earned, or less than nothing, shows no earned figure" do
    student(ethan, users(:lisa))
    assert_nil row(ethan)[:earned]
    earn(lesson(ethan, "2026-10-03 10:00"), -8_000, source: "chargeback")
    assert_equal [ -8_000, nil ], row(ethan).values_at(:earned_cents, :earned)
  end

  test "credit lines name who pays, and expired credit shows none" do
    student(ethan, users(:lisa))
    student(learners(:priya), users(:priya))
    credit(users(:lisa), 180, expires_on: Date.new(2027, 11, 30))
    credit(users(:priya), 120, expires_on: Date.new(2026, 12, 1))
    assert_equal [ { line: "Lisa has 3 h of tennis credit left, expires 30 Nov 2027", package_used: nil } ], row(ethan)[:credit]
    assert_equal [], row(learners(:priya))[:credit]
  end

  test "package_used is the share of the package booked or used" do
    student(ethan, users(:lisa))
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "per_lesson")
    purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: users(:lisa),
                                       hours: 10, price_cents: 95_500, expiry_weeks: 52, payout: "per_lesson")
    batch = credit(users(:lisa), 600, expires_on: Date.new(2027, 11, 30), purchase: purchase)
    CreditUse.create!(credit_batch: batch, lesson: lesson(ethan, "2026-11-07 10:00"), minutes: 420, status: "used")
    assert_equal [ { line: "Lisa has 3 h of tennis credit left, expires 30 Nov 2027", package_used: 0.7 } ], row(ethan)[:credit]
  end

  test "order: nothing taught first, then the latest lesson" do
    newcomer = Learner.create!(name: "Mia", birth_year: 2018)
    student(newcomer, users(:lisa), joined_on: Date.new(2026, 12, 10))
    student(ethan, users(:lisa))
    student(learners(:priya), users(:priya))
    lesson(ethan, "2026-11-07 10:00")
    lesson(learners(:priya), "2026-12-08 10:00", payer: users(:priya))
    names = overview[:students].map { _1[:name] }
    assert_equal [ "Mia", "Priya Lim", "Ethan" ], names.select { [ "Mia", "Priya Lim", "Ethan" ].include?(_1) }
    assert_equal "Mia", names.first
  end

  test "the count line and whether a package is on offer" do
    student(ethan, users(:lisa))
    assert_equal "1 student", overview[:count_line]
    assert_not overview[:packages_on_offer]
    Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "per_lesson")
    student(learners(:priya), users(:priya))
    assert_equal [ "2 students", true ], overview.values_at(:count_line, :packages_on_offer)
  end

  test "row_for gives one student's row, the same as the list's" do
    student(ethan, users(:lisa))
    student(learners(:priya), users(:priya))
    lesson(ethan, "2026-11-07 10:00")
    assert_equal row(ethan), Coach::StudentsOverview.new(coach, now: now).row_for(ethan.id)
  end

  # Requirements, "A student or parent who leaves", point 11: the coach isn't offered what would be refused.
  test "someone whose account is closed or switched off says so, and isn't in New lesson's list" do
    student(learners(:priya), users(:priya))
    student(ethan, users(:lisa))
    assert_nil row(learners(:priya))[:shut_line]
    listed = -> { Coach::StudentSearch.new(coach, query: "", now: now).call[:students].map { _1[:learner_name] } }
    assert_equal %w[Ethan Priya], listed.call.map { _1.split.first }.sort

    users(:priya).update_columns(closed_at: now)
    assert_equal "Priya is no longer on HiCoach.", row(learners(:priya))[:shut_line]
    assert_equal [ "Ethan" ], listed.call

    users(:lisa).update_columns(switched_off_at: now)
    assert_equal "Lisa's account is switched off.", row(ethan)[:shut_line]
    assert_empty listed.call
  end

  test "a child whose other parent is still here is that parent's to write to and book for" do
    student(ethan, users(:lisa))
    student(ethan, users(:marcus), joined_on: Date.new(2026, 8, 1))
    lesson(ethan, "2026-12-08 10:00")
    users(:lisa).update_columns(closed_at: now)
    assert_equal [ users(:marcus).id, "Marcus", nil ], row(ethan).values_at(:payer_id, :payer_first_name, :shut_line)
  end

  test "a child's card is for a parent who can still book for the child, not one who was removed" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
    [ users(:lisa), tom ].each { student(ethan, _1) }
    lesson(ethan, "2026-12-08 10:00", payer: tom)
    GuardianLink.create!(parent: users(:lisa), learner: ethan)
    his = GuardianLink.create!(parent: tom, learner: ethan)
    assert_equal tom.id, row(ethan)[:payer_id]
    his.destroy!
    assert_equal users(:lisa).id, row(ethan)[:payer_id]
  end

  test "row_for is nil for someone who is not the coach's student" do
    CoachStudent.create!(coach_profile: coach_profiles(:mei), payer: users(:nina), learner: learners(:nina), joined_on: Date.new(2026, 9, 1))
    assert_nil Coach::StudentsOverview.new(coach, now: now).row_for(learners(:nina).id)
    assert_nil Coach::StudentsOverview.new(coach, now: now).row_for("not-an-id")
  end
end
