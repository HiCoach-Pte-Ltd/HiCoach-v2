require "test_helper"

class Coach::StudentHistoryTest < ActiveSupport::TestCase
  def coach = coach_profiles(:daniel)
  def history(learner, page: 1) = Coach::StudentHistory.new(coach, learner.id, page: page, now: t("2026-12-12 08:45")).call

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
    assert_equal({ id: taught.id, starts_at: "2026-12-08T16:00:00+08:00", ends_at: "2026-12-08T17:00:00+08:00",
                   location_name: "Bishan court 2", class_title: nil, outcome: "S$76.28 earned" }, row)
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
    assert_equal [ "Cancelled for weather", "Cancelled by Lisa", "Cancelled by you", "Nobody accepted this lesson before it ended", "Declined" ],
                 [ rain, by_lisa, by_coach, other, declined ].map { outcome(_1) }
  end

  test "a lesson nobody cancelled says what did" do
    said = lambda do |reason, by: nil, detail: nil|
      gone = cancel(lesson("2026-12-05 09:00", status: "cancelled"), reason, by: by)
      gone.cancellation.update!(detail: detail)
      outcome(gone).tap { gone.cancellation.destroy!; gone.destroy! }
    end
    assert_equal "You didn't show up", said.call("coach_no_show", by: users(:lisa))
    assert_equal "Lisa's payment couldn't be held", said.call("failed_hold")
    assert_equal "Lisa's payment couldn't be held", said.call("series_cancelled")
    assert_equal "Payment not approved in time", said.call("failed_hold", detail: "not_approved")
    assert_equal "Payment couldn't be approved while HiCoach was closed", said.call("failed_hold", detail: "approval_shut")
    assert_equal "HiCoach couldn't reach the bank", said.call("failed_hold", detail: "out_of_reach")
    assert_equal "You skipped this week", said.call("week_skipped", by: users(:daniel))
    assert_equal "This week was skipped", said.call("week_skipped")
    assert_equal "You didn't answer in time", said.call("no_answer_from_coach")
    assert_equal "Another booking took this time", said.call("another_booking_accepted")
    assert_equal "The request was taken back", said.call("request_withdrawn", by: users(:lisa))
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

  def group_class(starts_at, status: "open", **attributes)
    GroupClass.create!(coach_profile: coach, sport: sports(:tennis), title: "Beginners' clinic", starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour,
                       capacity: 4, min_students: 2, location_name: "Kallang Tennis Centre", status: status, cancellation_window_hours: 24,
                       rates: [ 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 6000 } }, **attributes)
  end

  def place(group_class, **attributes)
    GroupClassPlace.create!(group_class: group_class, learner: ethan, payer: users(:lisa), status: "confirmed", **attributes)
  end

  test "a group class is in the history by its name, among the lessons, with what the coach earned from that student" do
    before = lesson("2026-11-01 09:00")
    ran = group_class("2026-11-10 09:00")
    CoachEarning.create!(coach_profile: coach, group_class_place: place(ran), amount_cents: 5_684, source: "class_charge", earned_at: ran.ends_at)
    after = lesson("2026-11-20 09:00")
    place(group_class("2026-12-20 09:00")) # still to come

    rows = history(ethan)[:lessons]
    assert_equal [ after.id, ran.id, before.id ], rows.map { _1[:id] }
    assert_equal({ id: ran.id, starts_at: "2026-11-10T09:00:00+08:00", ends_at: "2026-11-10T10:00:00+08:00",
                   location_name: "Kallang Tennis Centre", class_title: "Beginners' clinic", outcome: "S$56.84 earned" }, rows[1])
  end

  test "what became of a place in a class, in the history's words" do
    says = lambda do |group_class, **attributes|
      place(group_class, **attributes)
      history(ethan)[:lessons].find { _1[:id] == group_class.id }&.fetch(:outcome)
    end
    assert_equal "Taught", says.(group_class("2026-11-02 09:00"))
    missed = group_class("2026-11-03 09:00")
    NoShowReport.create!(group_class_place: place(missed), reported_by: users(:lisa), reported_at: missed.starts_at + 15.minutes, status: "accepted")
    assert_equal "You didn't show up", history(ethan)[:lessons].first[:outcome]
    { "weather" => "Cancelled for weather", "coach" => "Cancelled by you", "holiday" => "Cancelled by you", "too_few" => "Too few students" }.each_with_index do |(reason, words), i|
      assert_equal words, says.(group_class("2026-11-0#{i + 4} 09:00", status: "cancelled", cancelled_reason: reason)), reason
    end
    assert_nil says.(group_class("2026-11-09 09:00"), status: "cancelled"), "given up free"
  end

  test "pages run over lessons and classes together, each row once" do
    ids = 13.times.map { |i| lesson(format("2026-10-%02d 09:00", (2 * i) + 1)).id } +
          12.times.map { |i| group_class(format("2026-10-%02d 09:00", (2 * i) + 2)).tap { place(_1) }.id }
    first, second = [ 1, 2 ].map { |page| history(ethan, page: page) }
    assert_equal [ 20, 2, 5, nil ], [ first[:lessons].size, first[:next_page], second[:lessons].size, second[:next_page] ]
    shown = first[:lessons] + second[:lessons]
    assert_equal ids.sort, shown.map { _1[:id] }.sort
    assert_equal shown.map { _1[:starts_at] }.sort.reverse, shown.map { _1[:starts_at] }
  end
end
