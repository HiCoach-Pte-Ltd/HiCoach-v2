require "test_helper"

class Coach::StudentHistoryTest < ActiveSupport::TestCase
  def coach = coach_profiles(:daniel)
  def history(learner, page: 1) = Coach::StudentHistory.new(coach, learner.id, page: page).call

  # A child of Lisa's with no lessons in the sample data, so every row below is this test's own.
  def ethan = @ethan ||= Learner.create!(name: "Ethan", birth_year: 2019)

  def lesson(starts_at, status: "completed", learner: ethan, place: "Bishan court 2")
    Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learner, payer: users(:lisa), starts_at: t(starts_at),
                   ends_at: t(starts_at) + 1.hour, status: status, created_via: "student_booking", rate_cents: 8000,
                   cancellation_window_hours: 24, reserved_credit_minutes: 0, location_name: place)
  end

  def earn(lesson, cents, source: "lesson_charge")
    CoachEarning.create!(coach_profile: coach, lesson: lesson, amount_cents: cents, source: source, earned_at: lesson.ends_at + 5.minutes)
  end

  def cancel(lesson, reason, inside_window: false, by: users(:lisa))
    Cancellation.create!(lesson: lesson, reason: reason, inside_window: inside_window, cancelled_by: by)
    lesson
  end

  def outcome(lesson) = history(ethan)[:lessons].find { _1[:id] == lesson.id }[:outcome]

  test "a taught lesson says what the coach earned from it" do
    taught = lesson("2026-12-08 16:00")
    earn(taught, 7_628)
    row = history(ethan)[:lessons].first
    assert_equal({ id: taught.id, group_class_id: nil, class_title: nil, starts_at: "2026-12-08T16:00:00+08:00", ends_at: "2026-12-08T17:00:00+08:00",
                   location_name: "Bishan court 2", outcome: "S$76.28 earned" }, row)
  end

  test "a taught lesson with no money of its own says Taught" do
    assert_equal "Taught", outcome(lesson("2026-12-08 16:00"))
  end

  test "a chargeback takes its amount off, and at S$0 the row says Taught" do
    taught = lesson("2026-12-08 16:00")
    earn(taught, 8_000)
    earn(taught, -3_000, source: "chargeback")
    assert_equal "S$50 earned", outcome(taught)
    earn(taught, -5_000, source: "chargeback")
    assert_equal "Taught", outcome(taught)
  end

  test "a charged late cancellation says late cancel, even waived" do
    late = cancel(lesson("2026-11-28 09:00", status: "cancelled"), "student", inside_window: true)
    earn(late, 7_628, source: "cancellation_charge")
    assert_equal "S$76.28 late cancel", outcome(late)
    late.cancellation.update_columns(waived_minutes: 60, waived_by_id: users(:daniel).id)
    assert_equal "S$76.28 late cancel", outcome(late)
  end

  test "cancellations say who or why" do
    rain = cancel(lesson("2026-11-21 09:00", status: "cancelled"), "weather", by: users(:daniel))
    by_lisa = cancel(lesson("2026-12-05 09:00", status: "cancelled"), "student")
    by_coach = cancel(lesson("2026-11-14 09:00", status: "cancelled"), "coach", by: users(:daniel))
    other = cancel(lesson("2026-11-07 09:00", status: "cancelled"), "no_answer_from_student", by: nil)
    declined = lesson("2026-10-31 09:00", status: "declined")
    assert_equal [ "Rained off", "Cancelled by Lisa", "Cancelled by you", "Cancelled", "Declined" ],
                 [ rain, by_lisa, by_coach, other, declined ].map { outcome(_1) }
  end

  test "newest first, 20 a page" do
    lessons = (1..21).map { |day| lesson(format("2026-11-%02d 09:00", day)) }
    first = history(ethan)
    assert_equal lessons.reverse.first(20).map(&:id), first[:lessons].map { _1[:id] }
    assert_equal 2, first[:next_page]
    second = history(ethan, page: 2)
    assert_equal [ lessons.first.id ], second[:lessons].map { _1[:id] }
    assert_nil second[:next_page]
  end

  test "cancelled lessons stay in the order of their dates, whichever was cancelled first" do
    travel_to t("2026-12-10 12:00") do
      taught = lesson("2026-12-08 16:00")
      on_12th, on_26th, on_19th = %w[12 26 19].map { lesson("2026-12-#{_1} 09:00", status: "confirmed") }
      [ on_19th, on_12th, on_26th ].each do |booked|
        travel 1.hour
        booked.update!(status: "cancelled")
        cancel(booked, "student")
      end
      assert_equal [ on_26th, on_19th, on_12th, taught ].map(&:id), history(ethan)[:lessons].map { _1[:id] }
    end
  end

  test "only this student's finished lessons" do
    mine = lesson("2026-12-08 16:00")
    lesson("2026-12-20 16:00", status: "confirmed")
    lesson("2026-12-07 16:00", learner: learners(:chloe))
    assert_equal [ mine.id ], history(ethan)[:lessons].map { _1[:id] }
  end

  test "a cancellation the coach made because the parent asked says who asked" do
    asked = cancel(lesson("2026-12-05 09:00", status: "cancelled"), "student", by: users(:daniel))
    assert_equal "Cancelled by Lisa", outcome(asked)
  end

  def in_class(starts_at, learner: ethan, cents: nil, place: {}, **attributes)
    group_class = GroupClass.create!({ coach_profile: coach, sport: sports(:tennis), starts_at: t(starts_at), ends_at: t(starts_at) + 90.minutes,
                                       location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2, title: "Beginners' clinic",
                                       rates: { "2" => 6000, "3" => 5000, "4" => 5500 } }.merge(attributes))
    GroupClassPlace.create!(group_class: group_class, learner: learner, payer: users(:lisa), **place).tap do |taken|
      CoachEarning.create!(coach_profile: coach, group_class_place: taken, amount_cents: cents, source: "class_charge", earned_at: group_class.ends_at) if cents
    end
  end

  test "group classes are among the lessons, each with what happened" do
    lesson("2026-12-06 09:00")
    gone = { status: "cancelled", cancelled_at: t("2026-12-01 10:00") }
    came = in_class("2026-12-07 08:00", cents: 4_800)
    in_class("2026-12-05 08:00")
    in_class("2026-12-04 08:00", place: gone)
    in_class("2026-12-03 08:00", cents: 5_800, place: { **gone, late_charge_cents: 6_000 })
    in_class("2026-12-02 08:00", status: "cancelled", cancelled_reason: "coach")
    in_class("2026-12-01 08:00", place: { status: "cancelled" })
    in_class("2099-12-01 08:00")
    rows = history(ethan)[:lessons]
    assert_equal [ "S$48 earned", "Taught", "Taught", "Cancelled by Lisa", "S$58 late cancel", "Class cancelled" ], rows.map { _1[:outcome] }
    assert_equal({ id: came.id, group_class_id: came.group_class_id, class_title: "Beginners' clinic", starts_at: "2026-12-07T08:00:00+08:00",
                   ends_at: "2026-12-07T09:30:00+08:00", location_name: "Kallang Tennis Centre", outcome: "S$48 earned" }, rows.first)
  end

  test "a child who left with one parent and came with the other has one row for the class" do
    place = in_class("2026-12-05 08:00", place: { status: "cancelled", cancelled_at: t("2026-12-01 10:00") })
    GroupClassPlace.create!(group_class: place.group_class, learner: ethan, payer: users(:marcus))
    assert_equal [ "Taught" ], history(ethan)[:lessons].map { _1[:outcome] }
  end
end
