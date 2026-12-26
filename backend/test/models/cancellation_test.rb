require "test_helper"

class CancellationTest < ActiveSupport::TestCase
  def build(reason, **overrides)
    Cancellation.new({ lesson: lessons(:alex_sun), reason: reason, inside_window: false }.merge(overrides))
  end

  # Sat 12 Dec 2026 8:45 am, the sample world's "now".
  def now
    Time.zone.parse("2026-12-12 08:45")
  end

  # A late cancellation by the student of a lesson of the given length.
  def late_cancellation(minutes:)
    starts_at = Time.zone.parse("2026-12-13 12:00")
    lesson = create_confirmed(learner: :marcus, starts_at: starts_at, ends_at: starts_at + minutes.minutes)
    Cancellation.new(lesson: lesson, reason: "student", inside_window: true)
  end

  test "a waived late cancellation stays charged and gives the waived minutes back" do
    c = cancellations(:james_wong_late)
    assert c.charged?
    assert_equal 0, c.credit_back_minutes
    c.update!(waived_minutes: 60, waived_at: Time.current, waived_by: users(:daniel))
    assert c.charged?
    assert_equal 60, c.credit_back_minutes
  end

  test "an early student cancellation is free: not charged, no new credit" do
    c = build("student", inside_window: false)
    assert_not c.charged?
    assert_equal 0, c.credit_back_minutes
  end

  test "a cancelled free lesson is never charged, gives no credit back and has nothing to waive" do
    lessons(:alex_sun).update!(rate_cents: 0)
    [ build("weather", inside_window: true), build("student", inside_window: true) ].each do |c|
      assert_not c.charged?, c.reason
      assert_equal [ 0, 0 ], [ c.credit_back_minutes, c.waivable_max_minutes ], c.reason
    end
  end

  test "the coach's typed reason is kept as a note" do
    c = build("coach", inside_window: true, note: "The court is closed")
    assert c.valid?
    assert_equal "The court is closed", c.note
  end

  test "a coach-set student holiday inside the window is charged like the student cancelling late" do
    late = build("student_holiday", inside_window: true)
    assert late.charged?
    assert_equal 0, late.credit_back_minutes
  end

  test "a coach-set student holiday outside the window is cancelled free: no charge, no credit" do
    early = build("student_holiday", inside_window: false)
    assert_not early.charged?
    assert_equal 0, early.credit_back_minutes
  end

  test "coach holiday cancellations are never charged" do
    assert_not build("coach_holiday", inside_window: true).charged?
    assert_not build("coach_holiday", inside_window: false).charged?
  end

  test "a weather cancellation is charged and gives the lesson's length back" do
    c = build("weather", inside_window: true)
    assert c.charged?
    assert_equal 60, c.credit_back_minutes
  end

  test "once HiCoach decided what goes back, a weather cancellation gives no credit of its own" do
    c = build("weather", inside_window: true)
    Disagreement.create!(lesson: c.lesson, side: "student", opened_by: c.lesson.payer, opened_at: now, reason: "The court was dry.",
                         outcome: "refunded", refunded_minutes: 60, refunded_cents: 8000, decided_at: now)
    c.lesson.reload
    assert_equal [ true, 0 ], [ c.charged?, c.credit_back_minutes ]
  end

  test "cancellations for any other reason are not charged to the student" do
    (Cancellation::REASONS - %w[student student_holiday weather]).each do |reason|
      assert_not build(reason, inside_window: true).charged?, reason
    end
  end

  test "waiver: James Wong's late cancellation, up to the whole hour in 5-minute steps" do
    c = cancellations(:james_wong_late)
    assert_equal 60, c.waivable_max_minutes
    assert_equal (5..60).step(5).to_a, c.waiver_steps
    assert c.waivable?(now: now)
    assert c.waivable?(now: lessons(:james_wong_cancelled).ends_at + 14.days)
    assert_not c.waivable?(now: lessons(:james_wong_cancelled).ends_at + 14.days + 60)
  end

  test "a 45-minute lesson steps 5 ... 45; a maximum that is not a multiple of 5 is the last step" do
    assert_equal 45, late_cancellation(minutes: 45).waiver_steps.last
    assert_equal [ 55, 60, 62 ], Waivers.steps(62).last(3)
  end

  test "weather, or the student asked before the window, has nothing left to waive" do
    assert_equal 0, Cancellation.new(lesson: lessons(:priya_next_sunday), reason: "weather", inside_window: true).waivable_max_minutes
    assert_equal 0, Cancellation.new(lesson: lessons(:sarah_chen_dec_17), reason: "student", inside_window: false).waivable_max_minutes
    assert_not Cancellation.new(lesson: lessons(:priya_next_sunday), reason: "weather", inside_window: true).waivable?(now: now)
    assert_equal [], Cancellation.new(lesson: lessons(:priya_next_sunday), reason: "weather", inside_window: true).waiver_steps
  end

  test "a late coach-set student holiday can be waived up to the whole lesson" do
    assert_equal 60, Cancellation.new(lesson: lessons(:priya_next_sunday), reason: "student_holiday", inside_window: true).waivable_max_minutes
  end

  test "after a waiver the maximum stays, so the amount can be changed; the credit back adds the waiver" do
    c = cancellations(:james_wong_late)
    c.update!(waived_minutes: 35, waived_at: now, waived_by: users(:daniel))
    assert_equal [ 60, 35 ], [ c.waivable_max_minutes, c.credit_back_minutes ]
    assert c.waivable?(now: now)
  end

  test "an uncharged cancellation is not waivable" do
    c = Cancellation.new(lesson: lessons(:priya_next_sunday), reason: "coach", inside_window: true)
    assert_equal 0, c.waivable_max_minutes
    assert_not c.waivable?(now: now)
  end

  test "the reason is one of the fifteen known reasons" do
    assert_equal %w[student coach weather coach_no_show no_answer_from_coach no_answer_from_student failed_hold
                    series_cancelled student_holiday coach_holiday another_booking_accepted week_skipped request_withdrawn
                    link_declined account_switched_off].sort,
                 Cancellation::REASONS.sort
    Cancellation::REASONS.each { |r| assert build(r).valid?, r }
    assert_not build("changed_my_mind").valid?
    assert_not build(nil).valid?
  end

  test "cancelled_at defaults to now" do
    c = build("coach")
    c.valid?
    assert_not_nil c.cancelled_at
  end

  test "a lesson is cancelled once" do
    assert_not build("student", lesson: lessons(:james_wong_cancelled)).valid?
  end

  test "a skipped series week is a reason of its own, and is never charged" do
    c = build("week_skipped")
    assert c.valid?
    assert_not c.charged?
    assert_equal 0, c.credit_back_minutes
  end

  test "a waiver records the minutes given back, whole and above 0" do
    assert_nil cancellations(:james_wong_late).waived_minutes
    assert build("student", inside_window: true, waived_minutes: 35).valid?
    assert_not build("student", waived_minutes: 0).valid?
    assert_not build("student", inside_window: true, waived_minutes: 1.5).valid?
  end

  test "a waiver is one of the waiver steps: 5-minute steps, never past the most allowed" do
    assert_not build("student", inside_window: true, waived_minutes: 36).valid?
    assert_not build("student", inside_window: true, waived_minutes: 65).valid?
    assert build("student", inside_window: true, waived_minutes: 60).valid?
    # An early student cancellation is free: nothing charged, so nothing to waive.
    assert_not build("student", inside_window: false, waived_minutes: 36).valid?
    assert_not build("weather", inside_window: true, waived_minutes: 5).valid?
    assert_not build("coach", inside_window: true, waived_minutes: 5).valid?
  end
end
