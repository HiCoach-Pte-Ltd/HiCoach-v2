require "test_helper"

class CancellationTest < ActiveSupport::TestCase
  def build(reason, **overrides)
    Cancellation.new({ lesson: lessons(:alex_sun), reason: reason, inside_window: false }.merge(overrides))
  end

  test "a waived late cancellation stays charged and gives the credit back" do
    c = cancellations(:james_wong_late)
    assert c.charged?
    assert_not c.credit_returned?
    c.update!(waived_at: Time.current, waived_by: users(:daniel))
    assert c.charged?
    assert c.credit_returned?
  end

  test "an early student cancellation is charged and gives the credit back" do
    c = build("student", inside_window: false)
    assert c.charged?
    assert c.credit_returned?
  end

  test "a coach-set student holiday inside the window is charged like the student cancelling late" do
    late = build("student_holiday", inside_window: true)
    assert late.charged?
    assert_not late.credit_returned?
  end

  test "a coach-set student holiday outside the window is cancelled free: no charge, no credit" do
    early = build("student_holiday", inside_window: false)
    assert_not early.charged?
    assert_not early.credit_returned?
  end

  test "coach holiday cancellations are never charged" do
    assert_not build("coach_holiday", inside_window: true).charged?
    assert_not build("coach_holiday", inside_window: false).charged?
  end

  test "cancellations for any other reason are not charged to the student" do
    (Cancellation::REASONS - %w[student student_holiday]).each do |reason|
      assert_not build(reason, inside_window: true).charged?, reason
    end
  end

  test "the reason is one of the twelve known reasons" do
    assert_equal %w[student coach weather coach_no_show no_answer_from_coach no_answer_from_student failed_hold
                    series_cancelled student_holiday coach_holiday another_booking_accepted week_skipped].sort,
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
    assert_not c.credit_returned?
  end

  test "a waiver records the minutes given back, whole and above 0" do
    assert_nil cancellations(:james_wong_late).waived_minutes
    assert build("student", waived_minutes: 36).valid?
    assert_not build("student", waived_minutes: 0).valid?
    assert_not build("student", waived_minutes: 1.5).valid?
  end
end
