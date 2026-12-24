require "test_helper"

class Coach::LessonCardTest < ActiveSupport::TestCase
  test "a charged cancellation inside the window is a late cancellation" do
    card = Coach::LessonCard.call(lessons(:james_wong_cancelled))
    assert card[:late_cancellation]
    assert_equal "cancelled", card[:status]
  end

  test "a request or a link nobody answered in time has expired, and no other cancelled lesson has" do
    expired = %w[no_answer_from_coach no_answer_from_student another_booking_accepted coach].map do |reason|
      cancellations(:james_wong_late).update!(reason: reason)
      Coach::LessonCard.call(lessons(:james_wong_cancelled).reload)[:expired]
    end
    assert_equal [ true, true, false, false ], expired
    assert_not Coach::LessonCard.call(lessons(:marcus_today))[:expired]
  end

  test "a weather cancellation inside the window is charged, but is not a late cancellation" do
    cancellations(:james_wong_late).update!(reason: "weather")
    assert_not Coach::LessonCard.call(lessons(:james_wong_cancelled))[:late_cancellation]
  end

  test "a lesson weather stopped stays confirmed and says weather stopped it" do
    lesson = lessons(:marcus_today)
    assert_not Coach::LessonCard.call(lesson)[:weather_stopped]

    WeatherReport.create!(lesson: lesson, reported_by: users(:daniel), stopped_at: t("2026-12-12 09:20"), step_minutes: 15,
                          played_minutes: 30, unplayed_minutes: 30, reported_at: t("2026-12-12 09:25"))
    card = Coach::LessonCard.call(lesson.reload)
    assert card[:weather_stopped]
    assert_equal "confirmed", card[:status]
  end

  test "a waiting reschedule request shows the proposed time, and that the student asked" do
    card = Coach::LessonCard.call(lessons(:alex_next_sunday))
    assert_equal({ new_starts_at: "2026-12-13T07:00:00+08:00", new_ends_at: "2026-12-13T08:00:00+08:00", requested_by: "student" },
                 card[:reschedule])
  end

  test "a waiting reschedule request the coach sent says so" do
    lesson = lessons(:alex_next_sunday)
    reschedule_requests(:alex_moves_sunday).update!(requested_by: lesson.coach_profile.user)
    assert_equal "coach", Coach::LessonCard.call(lesson.reload)[:reschedule][:requested_by]
  end

  test "a reschedule request that was answered is not shown" do
    reschedule_requests(:alex_moves_sunday).update!(status: "declined")
    assert_nil Coach::LessonCard.call(lessons(:alex_next_sunday))[:reschedule]
  end

  test "a lesson without a note or place has nulls, not blanks" do
    card = Coach::LessonCard.call(lessons(:james_wong_cancelled))
    assert_nil card[:private_note]
  end

  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def cards(*fixtures, at: now) = Coach::LessonCard.for_list(fixtures.map { lessons(_1) }, now: at)

  test "in a list, a lesson with no private note of its own carries the student's previous one" do
    today, dec_19, jan_2, marcus = cards(:chloe_today, :chloe_dec_19, :chloe_jan_2, :marcus_today)
    note = "Unit #12-04, tell the guard it's the tennis coach"
    assert_equal [ note, nil ], today.values_at(:private_note, :private_note_from)
    assert_equal [ note, "Sat 12 Dec" ], dec_19.values_at(:private_note, :private_note_from)
    assert_equal [ note, "Sat 12 Dec" ], jan_2.values_at(:private_note, :private_note_from)
    assert_equal [ "Bring the ball machine", nil ], marcus.values_at(:private_note, :private_note_from)
  end

  test "in a list, a note written or emptied on a later lesson is the one the next lesson carries" do
    lessons(:chloe_dec_19).update!(coach_private_note: "Court 3 this week")
    assert_equal [ "Court 3 this week", "Sat 19 Dec" ], cards(:chloe_jan_2).first.values_at(:private_note, :private_note_from)
    lessons(:chloe_dec_19).update!(coach_private_note: "")
    assert_equal [ [ nil, nil ], [ nil, nil ] ], cards(:chloe_dec_19, :chloe_jan_2).map { _1.values_at(:private_note, :private_note_from) }
  end

  test "in a list, only a lesson still to come carries a previous note, and the list reads them in one query" do
    assert_equal [ nil, nil ], cards(:chloe_dec_19, at: t("2026-12-19 13:00")).first.values_at(:private_note, :private_note_from)
    list = %i[chloe_dec_19 chloe_jan_2 priya_next_sunday alex_next_sunday].map { lessons(_1) }
    assert_queries_count(1) { Coach::PreviousNotes.private_for(list, now: now) }
  end

  test "in a list, one student's private note is never on another student's lesson" do
    chloe, priya = cards(:chloe_dec_19, :priya_next_sunday)
    assert_equal "Unit #12-04, tell the guard it's the tennis coach", chloe[:private_note]
    assert_nil priya[:private_note]
  end
end
