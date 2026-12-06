require "test_helper"

class Coach::LessonCardTest < ActiveSupport::TestCase
  test "a charged cancellation inside the window is a late cancellation" do
    card = Coach::LessonCard.call(lessons(:james_wong_cancelled))
    assert card[:late_cancellation]
    assert_equal "cancelled", card[:status]
  end

  test "a weather cancellation inside the window is charged, but is not a late cancellation" do
    cancellations(:james_wong_late).update!(reason: "weather")
    assert_not Coach::LessonCard.call(lessons(:james_wong_cancelled))[:late_cancellation]
  end

  test "a waiting reschedule request shows the proposed time" do
    card = Coach::LessonCard.call(lessons(:alex_next_sunday))
    assert_equal({ new_starts_at: "2026-12-13T07:00:00+08:00", new_ends_at: "2026-12-13T08:00:00+08:00" }, card[:reschedule])
  end

  test "a reschedule request that was answered is not shown" do
    reschedule_requests(:alex_moves_sunday).update!(status: "declined")
    assert_nil Coach::LessonCard.call(lessons(:alex_next_sunday))[:reschedule]
  end

  test "a lesson without a note or place has nulls, not blanks" do
    card = Coach::LessonCard.call(lessons(:james_wong_cancelled))
    assert_nil card[:private_note]
  end
end
