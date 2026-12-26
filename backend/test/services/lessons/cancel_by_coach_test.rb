require "test_helper"

module Lessons
  class CancelByCoachTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026 8:45 am: Marcus 9:00 am and Chloe 11:00 am today, Priya Sun 13 Dec 8:00 am (all
    # less than 24 hours away); Sarah Chen Thu 17 Dec 6:00 pm.
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def chloe = recurring_series(:chloe_saturdays)

    # Other with the typed note "Court closed" unless the test says otherwise.
    def cancel(fixture, reason, scope: "this_lesson", now: self.now, note: ("Court closed" if reason == "other"), detail: nil)
      lesson = fixture.is_a?(Symbol) ? lessons(fixture) : fixture
      CancelByCoach.new(coach, lesson, reason: reason, scope: scope, now: now, note: note, detail: detail).call
    end

    def refused(fixture, reason, **options)
      assert_raises(::Requests::Refused) { cancel(fixture, reason, **options) }
    end

    def refusal(fixture, reason, **options) = refused(fixture, reason, **options).code

    def free?(starts_at)
      date = starts_at.to_date
      slots = Coach::FreeSlots.new(coach, date: date, length_minutes: 60, now: now).call[:slots]
      slots.find { _1[:starts_at] == starts_at.iso8601 }[:state] == "free"
    end

    test "cancelling Priya's Sun 13 Dec lesson, Other: a penalty point" do
      cancel(:priya_next_sunday, "other")
      l = lessons(:priya_next_sunday).reload
      assert_equal [ "cancelled", "coach", false ], [ l.status, l.cancellation.reason, l.cancellation.charged? ]
      assert_equal [ users(:daniel), true, now ], [ l.cancellation.cancelled_by, l.cancellation.inside_window, l.cancellation.cancelled_at ]
      point = coach.penalty_points.sole
      assert_equal [ l, "cancelled_within_24_hours", now ], [ point.lesson, point.reason, point.given_at ]
    end

    test "the payer is told, with the reason and the lesson's time" do
      cancel(:chloe_today, "other")
      n = Notification.find_by!(kind: "lesson_cancelled_by_coach")
      assert_equal [ users(:lisa), lessons(:chloe_today), chloe ], [ n.user, n.lesson, n.recurring_series ]
      assert_equal({ "reason" => "coach", "starts_at" => "2026-12-12T11:00:00+08:00", "ends_at" => "2026-12-12T12:00:00+08:00",
                     "scope" => "this_lesson", "note" => "Court closed",
                     "lessons" => [ { "starts_at" => "2026-12-12T11:00:00+08:00", "ends_at" => "2026-12-12T12:00:00+08:00" } ] }, n.data)
    end

    test "Other's typed note is optional, kept on the cancellation for the student and HiCoach" do
      assert_no_difference([ "Cancellation.count", "Notification.count", "PenaltyPoint.count" ]) do
        long = refused(:priya_next_sunday, "other", note: "a" * 301)
        assert_equal [ "reason_needed", "Keep the reason to 300 characters." ], [ long.code, long.message ]
      end
      cancel(:priya_next_sunday, "other", note: "  My car broke   down.\n ")
      assert_equal "My car broke down.", lessons(:priya_next_sunday).reload.cancellation.note
      assert_equal "My car broke down.", Notification.find_by!(kind: "lesson_cancelled_by_coach").data["note"]
      cancel(:alex_next_sunday, "other", note: "  ")
      assert_nil lessons(:alex_next_sunday).reload.cancellation.note
    end

    test "the student asked, and Other, keep the detail picked; weather keeps none; a detail that isn't one is refused" do
      assert_equal "invalid_reason", refusal(:priya_next_sunday, "other", detail: "bored")
      cancel(:priya_next_sunday, "other", note: nil, detail: "family_emergency")
      cancellation = lessons(:priya_next_sunday).reload.cancellation
      assert_equal [ "coach", "family_emergency", nil ], [ cancellation.reason, cancellation.detail, cancellation.note ]
      assert_equal "family_emergency", Notification.find_by!(kind: "lesson_cancelled_by_coach").data["detail"]
      assert_equal "Family emergency", Copy.cancel_detail("coach", "family_emergency")

      cancel(:alex_next_sunday, "student_asked", detail: "unwell")
      assert_equal [ "student", "unwell" ], lessons(:alex_next_sunday).reload.cancellation.then { [ _1.reason, _1.detail ] }
      assert_equal "Feeling unwell", Copy.cancel_detail("student", "unwell")
      assert_equal "Sick", Copy.cancel_detail("coach", "unwell")

      cancel(:marcus_today, "weather", detail: "unwell")
      assert_nil lessons(:marcus_today).reload.cancellation.detail
    end

    test "the student asked keeps a note too; weather keeps none" do
      cancel(:priya_next_sunday, "student_asked", note: "She has a cold")
      assert_equal "She has a cold", lessons(:priya_next_sunday).reload.cancellation.note
      cancel(:marcus_today, "weather", note: "Thunder")
      assert_nil lessons(:marcus_today).reload.cancellation.note
      assert_not Notification.where(kind: "lesson_cancelled_by_coach", lesson: lessons(:marcus_today)).sole.data.key?("note")
    end

    test "test_penalty_boundary: exactly 24 hours away gives no point; a minute less gives one" do
      l = lessons(:priya_next_sunday)
      cancel(l, "other", now: l.starts_at - 24.hours)
      assert_equal 0, coach.penalty_points.count
      other = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 08:00"), ends_at: t("2026-12-14 09:00"))
      cancel(other, "other", now: other.starts_at - 24.hours + 60)
      assert_equal [ other ], coach.penalty_points.map(&:lesson)
    end

    test "more than 24 hours away, Other: no point" do
      cancel(:sarah_chen_dec_17, "other")
      assert_equal 0, coach.penalty_points.count
    end

    test "weather and the student asked, within 24 hours: charged, no penalty point" do
      cancel(:marcus_today, "weather"); cancel(:priya_next_sunday, "student_asked")
      assert_equal 0, coach.penalty_points.count
      assert_equal [ "weather", true, 60 ], lessons(:marcus_today).reload.cancellation.then { [ _1.reason, _1.charged?, _1.credit_back_minutes ] }
      assert_equal [ "student", true, true ], lessons(:priya_next_sunday).reload.cancellation.then { [ _1.reason, _1.charged?, _1.inside_window ] }
    end

    test "the student asked before the window: cancelled free, nothing to waive" do
      cancel(:sarah_chen_dec_17, "student_asked")
      c = lessons(:sarah_chen_dec_17).reload.cancellation
      assert_equal [ "student", false, false, 0, 0 ], [ c.reason, c.inside_window, c.charged?, c.credit_back_minutes, c.waivable_max_minutes ]
    end

    test "weather can be the reason only from 2 hours before the lesson" do
      l = lessons(:priya_next_sunday)
      assert_no_difference([ "Cancellation.count", "Notification.count" ]) do
        r = refused(l, "weather", now: l.starts_at - 2.hours - 60)
        assert_equal [ "invalid_reason", "A lesson can be cancelled for weather from 2 hours before it starts." ], [ r.code, r.message ]
      end
      cancel(l, "weather", now: l.starts_at - 2.hours)
      assert_equal "weather", l.reload.cancellation.reason
    end

    test "the reasons offered: weather only for one lesson close to its start; none for a link not accepted" do
      assert_equal %w[weather student_asked other], CancelByCoach.reasons_for(lessons(:chloe_today), scope: "this_lesson", now: t("2026-12-12 09:00"))
      assert_equal %w[student_asked other], CancelByCoach.reasons_for(lessons(:chloe_today), scope: "this_lesson", now: now)
      assert_equal %w[student_asked other], CancelByCoach.reasons_for(lessons(:chloe_today), scope: "all_later", now: t("2026-12-12 09:00"))
      lessons(:chloe_today).update!(status: "waiting_for_student")
      assert_equal [], CancelByCoach.reasons_for(lessons(:chloe_today), scope: "this_lesson", now: t("2026-12-12 09:00"))
    end

    test "24 hours is counted in Singapore time across midnight" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 00:30"), ends_at: t("2026-12-14 01:30"))
      cancel(l, "other", now: t("2026-12-13 00:31"))
      assert_equal [ l ], coach.penalty_points.map(&:lesson)
    end

    test "all later on Chloe's series: Sat 12, 19 Dec and 2 Jan cancelled, one point, the series ends and holds nothing" do
      cancelled = cancel(:chloe_today, "other", scope: "all_later")
      assert_equal [ lessons(:chloe_today), lessons(:chloe_dec_19), lessons(:chloe_jan_2) ], cancelled
      assert_equal %w[cancelled cancelled cancelled], [ lessons(:chloe_today), lessons(:chloe_dec_19), lessons(:chloe_jan_2) ].map { _1.reload.status }
      assert_equal [ 1, "cancelled" ], [ coach.penalty_points.count, chloe.reload.status ]
      assert_equal lessons(:chloe_today), coach.penalty_points.sole.lesson
      assert_nil Series::Holds.holder(coach, t("2027-02-13 11:00"), t("2027-02-13 12:00"))
    end

    test "all later tells the payer once, listing every lesson cancelled" do
      cancel(:chloe_today, "other", scope: "all_later")
      n = Notification.where(kind: "lesson_cancelled_by_coach").sole
      assert_equal [ users(:lisa), lessons(:chloe_today), chloe, "all_later" ], [ n.user, n.lesson, n.recurring_series, n.data["scope"] ]
      assert_equal [ "2026-12-12T11:00:00+08:00", "2026-12-19T11:00:00+08:00", "2027-01-02T11:00:00+08:00" ], n.data["lessons"].map { _1["starts_at"] }
      assert_equal "2027-01-02T12:00:00+08:00", n.data["lessons"].last["ends_at"]
    end

    test "all later: weeks beyond the created ones are never created" do
      cancel(:chloe_today, "other", scope: "all_later")
      assert_equal [], Series::Extend.new(chloe, now: t("2026-12-20 03:17")).call
      refute Lesson.exists?(recurring_series: chloe, series_usual_starts_at: t("2027-01-09 11:00"))
    end

    test "all later gives a point for each lesson less than 24 hours away" do
      lessons(:chloe_dec_19).move_to!(t("2026-12-13 07:00"), t("2026-12-13 08:00"))
      cancel(:chloe_today, "other", scope: "all_later")
      assert_equal [ lessons(:chloe_today), lessons(:chloe_dec_19) ].sort_by(&:id), coach.penalty_points.map(&:lesson).sort_by(&:id)
    end

    test "weather cancels one lesson, never a series: all later for weather is refused" do
      assert_no_difference([ "Cancellation.count", "Notification.count" ]) do
        r = refused(:chloe_today, "weather", scope: "all_later", now: t("2026-12-12 10:00"))
        assert_equal [ "invalid_reason", "Weather cancels one lesson, not all future lessons. Pick another reason, or cancel this lesson only." ], [ r.code, r.message ]
      end
      assert_equal "active", chloe.reload.status
    end

    test "all later from a later lesson leaves the earlier ones alone" do
      cancel(:chloe_dec_19, "other", scope: "all_later")
      assert_equal %w[confirmed cancelled cancelled], [ lessons(:chloe_today), lessons(:chloe_dec_19), lessons(:chloe_jan_2) ].map { _1.reload.status }
      assert_equal "cancelled", chloe.reload.status
      assert_equal 0, coach.penalty_points.count
    end

    test "all later on Ravi's Mondays: his Mon 18 Jan time is no longer held" do
      assert_equal recurring_series(:ravi_mondays), Series::Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
      cancel(:ravi_nair_dec_14, "other", scope: "all_later")
      assert_nil Series::Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
      assert_equal %w[cancelled cancelled cancelled], %i[ravi_nair_dec_14 ravi_nair_dec_21 ravi_nair_dec_28].map { lessons(_1).reload.status }
    end

    test "cancelling one series lesson frees that week's time; the series goes on" do
      cancel(:chloe_dec_19, "other")
      assert free?(t("2026-12-19 11:00"))
      assert_equal [ "active", "confirmed" ], [ chloe.reload.status, lessons(:chloe_jan_2).reload.status ]
      refute SeriesWeek.exists?(recurring_series: chloe, usual_starts_at: t("2026-12-19 11:00"))
    end

    test "cancelling Alex's lesson closes his waiting reschedule request" do
      cancel(:alex_next_sunday, "other")
      assert_equal "lapsed", reschedule_requests(:alex_moves_sunday).reload.status
      refute Notification.exists?(kind: %w[reschedule_declined reschedule_accepted])
    end

    test "all later closes the waiting reschedule requests of every lesson it cancels" do
      waiting = RescheduleRequest.create!(lesson: lessons(:chloe_jan_2), requested_by: users(:lisa), scope: "this_lesson",
                                          new_starts_at: t("2027-01-03 11:00"), new_ends_at: t("2027-01-03 12:00"))
      cancel(:chloe_today, "other", scope: "all_later")
      assert_equal "lapsed", waiting.reload.status
    end

    test "a link accepted since the coach asked to take it back: nothing is cancelled, and the coach reads why" do
      r = assert_raises(::Requests::Refused) { CancelByCoach.new(coach_profiles(:daniel), lessons(:priya_next_sunday), reason: nil, scope: "this_lesson", now: t("2026-12-12 07:00")).call }
      assert_equal [ "invalid_reason", "This lesson was accepted, so it's booked now and nothing is cancelled. To cancel it, choose Cancel again and say why." ],
                   [ r.code, r.message ]
      assert_equal "confirmed", lessons(:priya_next_sunday).reload.status
    end

    test "a lesson link the student hasn't accepted is withdrawn: no reason, no charge, no penalty point" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 18:00"), ends_at: t("2026-12-12 19:00"), status: "waiting_for_student")
      cancel(link, nil)
      c = link.reload.cancellation
      assert_equal [ "cancelled", "coach", false, nil, 0 ], [ link.status, c.reason, c.charged?, c.note, c.waivable_max_minutes ]
      assert_equal 0, coach.penalty_points.count
      n = Notification.find_by!(kind: "lesson_cancelled_by_coach")
      assert_equal [ users(:marcus), true ], [ n.user, n.data["link_withdrawn"] ]
    end

    test "withdrawing a link ignores whatever reason is sent" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 18:00"), ends_at: t("2026-12-12 19:00"), status: "waiting_for_student")
      cancel(link, "other", note: nil)
      assert_equal [ "cancelled", nil ], [ link.reload.status, link.cancellation.note ]
      assert_equal 0, coach.penalty_points.count
    end

    test "a part credit, part card lesson cancelled for weather keeps both payments and gives the length back" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:30"), reserved_credit_minutes: 60)
      cancel(l, "weather", now: l.starts_at - 1.hour)
      assert_equal [ true, 90 ], [ l.reload.cancellation.charged?, l.cancellation.credit_back_minutes ]
    end

    test "a free lesson cancelled for weather: not charged, no credit back, nothing to waive" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 18:00"), ends_at: t("2026-12-12 19:00"), rate_cents: 0)
      cancel(l, "weather", now: l.starts_at - 1.hour)
      c = l.reload.cancellation
      assert_equal [ "weather", false, 0, 0 ], [ c.reason, c.charged?, c.credit_back_minutes, c.waivable_max_minutes ]
    end

    test "test_second_call_changes_nothing" do
      cancel(:priya_next_sunday, "other")
      assert_no_difference([ "Cancellation.count", "PenaltyPoint.count", "Notification.count" ]) do
        assert_equal "not_cancellable", refusal(:priya_next_sunday, "other")
      end
    end

    test "a lesson that has started cannot be cancelled" do
      assert_equal "not_cancellable", refusal(:marcus_today, "other", now: t("2026-12-12 09:05"))
      assert_equal "not_cancellable", refusal(:marcus_today, "other", now: t("2026-12-12 09:00"))
    end

    test "a request waiting for the coach, a completed or a declined lesson cannot be cancelled" do
      assert_equal "not_cancellable", refusal(:priya_request, "other")
      assert_equal "not_cancellable", refusal(:priya_done, "other")
    end

    test "an unknown reason or scope is refused and changes nothing" do
      assert_no_difference([ "Cancellation.count", "Notification.count" ]) do
        assert_equal "invalid_reason", refusal(:priya_next_sunday, "rain")
        assert_equal "invalid_reason", refusal(:priya_next_sunday, "coach_other")
        assert_equal "invalid_scope", refusal(:priya_next_sunday, "other", scope: "until")
        assert_equal "invalid_scope", refusal(:priya_next_sunday, "other", scope: "all_later")   # not a series lesson
      end
    end

    def series_change(fixture, scope:, until_on: nil, by: users(:lisa))
      l = lessons(fixture)
      RescheduleRequest.create!(lesson: l, requested_by: by, scope: scope, until_on: until_on,
                                new_starts_at: l.starts_at + 22.hours, new_ends_at: l.ends_at + 22.hours, created_at: now - 60)
    end

    test "all later lapses a waiting series change on an earlier lesson whose weeks cover it; it can't be accepted" do
      change = series_change(:chloe_today, scope: "all_later")
      cancel(:chloe_dec_19, "other", scope: "all_later")
      assert_equal "lapsed", change.reload.status
      assert_equal "not_waiting", assert_raises(::Requests::Refused) {
        Reschedules::Answer.new(change, by: users(:daniel), accept: true, now: now).call
      }.code
      assert_equal t("2026-12-12 11:00"), lessons(:chloe_today).reload.starts_at
    end

    test "all later leaves an earlier lesson's one-lesson request and a period ending before its week waiting" do
      one = series_change(:chloe_today, scope: "this_lesson")
      period = series_change(:chloe_today, scope: "until", until_on: Date.new(2026, 12, 19))
      covering = series_change(:chloe_today, scope: "until", until_on: Date.new(2027, 1, 2))
      cancel(:chloe_jan_2, "other", scope: "all_later")
      assert_equal %w[waiting waiting lapsed], [ one, period, covering ].map { _1.reload.status }
    end

    # Sat 26 Dec is skipped, so "Until when?" doesn't list it (Coach::SeriesChangeOptions.until_offered).
    test "a change until a skipped week moves the same lessons as one until the week before" do
      moved = [ Date.new(2026, 12, 19), Date.new(2026, 12, 26) ].map do |until_on|
        starts = nil
        Lesson.transaction(requires_new: true) do
          change = series_change(:chloe_today, scope: "until", until_on: until_on)
          Reschedules::Answer.new(change, by: users(:daniel), accept: true, now: now).call
          starts = Lesson.where(recurring_series: recurring_series(:chloe_saturdays), status: "confirmed").order(:starts_at).pluck(:starts_at)
          raise ActiveRecord::Rollback
        end
        starts
      end
      assert_equal moved.first, moved.last
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-20 09:00"), t("2027-01-02 11:00") ], moved.first.first(3)
    end

    test "the details of a lesson left from an ended series show no series" do
      cancel(:chloe_dec_19, "other", scope: "all_later")
      d = Coach::LessonDetails.new(coach, lessons(:chloe_today).reload, now: now).call
      assert_nil d[:series]
      assert_equal "confirmed", d.dig(:lesson, :status)
    end

    test "a lesson left from an ended series can be cancelled on its own, not with all later" do
      cancel(:chloe_dec_19, "other", scope: "all_later")
      assert_no_difference([ "Cancellation.count", "Notification.count" ]) do
        assert_equal "invalid_scope", refusal(:chloe_today, "other", scope: "all_later")
      end
      assert_equal "invalid_scope", assert_raises(::Requests::Refused) {
        Lessons::CancelByCoach.check!(lessons(:chloe_today).reload, scope: "all_later", now: now)
      }.code
      cancel(:chloe_today, "other")
      assert_equal "cancelled", lessons(:chloe_today).reload.status
    end

    test "the schedule card of a lesson left from an ended series shows no series" do
      assert_not_nil Coach::LessonCard.new(lessons(:chloe_today)).call[:series]
      cancel(:chloe_dec_19, "other", scope: "all_later")
      assert_nil Coach::LessonCard.new(lessons(:chloe_today).reload).call[:series]
    end
  end
end
