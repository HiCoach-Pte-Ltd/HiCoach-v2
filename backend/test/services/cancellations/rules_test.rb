require "test_helper"

module Cancellations
  class RulesTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026 8:45 am; Priya's lesson is Sun 13 Dec 8:00 am (23 h 15 min away), S$80 on card.
    def now
      t("2026-12-12 08:45")
    end

    def decide(fixture, kind, **options)
      Cancellations::Rules.decide(lesson: lessons(fixture), kind: kind, now: now, **options)
    end

    test "Other, less than 24 hours away: not charged, hold released, a penalty point" do
      d = decide(:priya_next_sunday, "coach_other")
      assert_equal [ "coach", false, true, "cancelled_within_24_hours" ], [ d.reason, d.charged, d.reserved_credits_returned, d.penalty_reason ]
      assert_equal [ true, true, 0 ], [ d.within_24_hours, d.inside_window, d.credit_back_minutes ]
    end

    test "Other, more than 24 hours away: no penalty point" do
      d = decide(:sarah_chen_dec_17, "coach_other")
      assert_equal [ false, false, nil ], [ d.within_24_hours, d.inside_window, d.penalty_reason ]
    end

    test "test_penalty_boundary" do
      l = lessons(:priya_next_sunday)
      assert_nil Cancellations::Rules.decide(lesson: l, kind: "coach_other", now: l.starts_at - 24.hours).penalty_reason
      assert_equal "cancelled_within_24_hours", Cancellations::Rules.decide(lesson: l, kind: "coach_other", now: l.starts_at - 24.hours + 60).penalty_reason
    end

    test "the window boundary follows the lesson's own window" do
      l = lessons(:priya_next_sunday)
      l.cancellation_window_hours = 48
      assert Cancellations::Rules.decide(lesson: l, kind: "coach_student_asked", now: l.starts_at - 48.hours + 60).inside_window
      assert_not Cancellations::Rules.decide(lesson: l, kind: "coach_student_asked", now: l.starts_at - 48.hours).inside_window
    end

    test "a night-before window closes at its time on the day before the lesson, Singapore time" do
      l = lessons(:priya_next_sunday)
      l.cancellation_night_before_minute = 20 * 60
      closes = (l.starts_at.in_time_zone.to_date - 1).in_time_zone + 20.hours
      assert_equal closes, l.cancellation_window_closes_at
      assert Cancellations::Rules.decide(lesson: l, kind: "coach_student_asked", now: closes + 60).inside_window
      assert_not Cancellations::Rules.decide(lesson: l, kind: "coach_student_asked", now: closes).inside_window
    end

    test "the night before an early lesson is the evening before it in Singapore, where the day starts 8 hours sooner than in UTC" do
      early = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:00"), cancellation_night_before_minute: 20 * 60)
      assert_not Cancellations::Rules.decide(lesson: early, kind: "coach_student_asked", now: t("2026-12-13 20:00")).charged
      assert Cancellations::Rules.decide(lesson: early, kind: "coach_student_asked", now: t("2026-12-13 20:01")).charged
    end

    test "weather gives the lesson's length back: 90 minutes is 1 h 30 min of credit" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:30"))
      d = Cancellations::Rules.decide(lesson: l, kind: "coach_weather", now: now)
      assert d.charged
      assert_equal 90, d.credit_back_minutes
      assert_nil d.penalty_reason
    end

    test "weather within 24 hours: charged, credits used, no penalty point" do
      d = decide(:priya_next_sunday, "coach_weather")
      assert_equal [ "weather", true, false, 60, nil ], [ d.reason, d.charged, d.reserved_credits_returned, d.credit_back_minutes, d.penalty_reason ]
    end

    test "the student asked, inside the window: charged, nothing back" do
      d = decide(:priya_next_sunday, "coach_student_asked")
      assert_equal [ "student", true, true, 0 ], [ d.reason, d.inside_window, d.charged, d.credit_back_minutes ]
      assert_equal [ false, nil ], [ d.reserved_credits_returned, d.penalty_reason ]
    end

    test "the student asked, before the window: free. Not charged, reserved credits back, no new credit" do
      d = decide(:sarah_chen_dec_17, "coach_student_asked")
      assert_equal [ "student", false, false, true, 0 ], [ d.reason, d.inside_window, d.charged, d.reserved_credits_returned, d.credit_back_minutes ]
      assert_nil d.penalty_reason
    end

    test "a holiday the student sets cancels like they do: charged inside the window, free before it" do
      inside, before = decide(:priya_next_sunday, "student_holiday"), decide(:sarah_chen_dec_17, "student_holiday")
      assert_equal [ true, false, 0 ], [ inside.charged, inside.reserved_credits_returned, inside.credit_back_minutes ]
      assert_equal [ false, true, 0 ], [ before.charged, before.reserved_credits_returned, before.credit_back_minutes ]
    end

    test "a lesson the student never accepted costs nobody anything, whoever cancels it and however late" do
      lessons(:priya_next_sunday).status = "waiting_for_student"
      %w[student student_holiday coach_other coach_weather coach_student_asked].each do |kind|
        d = decide(:priya_next_sunday, kind)
        assert_equal [ false, true, 0, nil ], [ d.charged, d.reserved_credits_returned, d.credit_back_minutes, d.penalty_reason ], kind
      end
    end

    test "a free lesson is never charged and gives no credit back, for weather or a late cancellation" do
      lessons(:priya_next_sunday).update!(rate_cents: 0)
      %w[coach_weather coach_student_asked coach_other].each do |kind|
        d = decide(:priya_next_sunday, kind)
        assert_equal [ false, true, 0 ], [ d.charged, d.reserved_credits_returned, d.credit_back_minutes ], kind
      end
    end

    test "a lesson link taken back before the student accepts: no charge, no penalty point, however close" do
      d = decide(:priya_next_sunday, "link_withdrawn")
      assert_equal [ "coach", false, true, 0, nil ], [ d.reason, d.charged, d.reserved_credits_returned, d.credit_back_minutes, d.penalty_reason ]
      assert d.within_24_hours
    end

    test "weather opens 2 hours before the lesson starts" do
      l = lessons(:priya_next_sunday)
      assert Cancellations::Rules.weather_open?(l, now: l.starts_at - 2.hours)
      assert Cancellations::Rules.weather_open?(l, now: l.starts_at - 5.minutes)
      assert_not Cancellations::Rules.weather_open?(l, now: l.starts_at - 2.hours - 60)
    end

    test "a skipped week is never charged and gives reserved credits back" do
      d = decide(:chloe_dec_19, "week_skipped")
      assert_equal [ "week_skipped", false, true, nil, 0 ], [ d.reason, d.charged, d.reserved_credits_returned, d.penalty_reason, d.credit_back_minutes ]
    end

    test "a holiday counts 24 hours from when it is set" do
      assert_equal "holiday_within_24_hours", Cancellations::Rules.decide(lesson: lessons(:ravi_nair_dec_14), kind: "coach_holiday", now: t("2026-12-13 20:00")).penalty_reason
      d = Cancellations::Rules.decide(lesson: lessons(:ravi_nair_dec_14), kind: "coach_holiday", now: t("2026-12-13 20:00"), set_at: t("2026-12-13 18:00"))
      assert_nil d.penalty_reason
      assert_equal [ "coach_holiday", false, true ], [ d.reason, d.charged, d.reserved_credits_returned ]
    end

    test "a request declined for another booking, left unanswered or taken back costs nobody anything" do
      %w[another_booking_accepted no_answer_from_coach request_withdrawn].each do |kind|
        d = decide(:priya_request, kind)
        assert_equal [ kind, false, true, 0, nil ], [ d.reason, d.charged, d.reserved_credits_returned, d.credit_back_minutes, d.penalty_reason ], kind
      end
    end

    test "an hour before the lesson, only the coach's own reason and their holiday give a point" do
      lesson = lessons(:priya_next_sunday)
      with_point = Cancellations::Rules::KINDS.keys.select do |kind|
        Cancellations::Rules.decide(lesson: lesson, kind: kind, now: lesson.starts_at - 1.hour).penalty_reason
      end
      assert_equal %w[coach_holiday coach_other], with_point.sort
    end

    test "an unknown kind is refused" do
      assert_equal "invalid_reason", assert_raises(Requests::Refused) { decide(:priya_next_sunday, "changed_my_mind") }.code
    end

    test "the credit the rules give back for a recorded cancellation" do
      assert_equal [ 60, 0, 0, 0, 0 ],
                   %w[weather student student_holiday coach week_skipped]
                     .map { |reason| Cancellations::Rules.credit_back_minutes(reason: reason, lesson_minutes: 60) }
      assert_equal 0, Cancellations::Rules.credit_back_minutes(reason: "weather", lesson_minutes: 60, free: true)
    end
  end
end
