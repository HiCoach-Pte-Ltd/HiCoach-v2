require "test_helper"

module Requests
  class AcceptSeriesTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def sarah_koh = recurring_series(:sarah_koh_wednesdays)

    def accept(series = sarah_koh, at: now)
      AcceptSeries.new(coach, series, now: at).call
    end

    def refusal(series = sarah_koh, at: now)
      assert_raises(Requests::Refused) { accept(series, at: at) }
    end

    # Another series request, Marcus Tan's unless said otherwise, like Sarah Koh's.
    def other_series(learner: :marcus, **attributes)
      sarah_koh.dup.tap do |s|
        s.update!({ learner: learners(learner), payer: learners(learner).user, created_at: t("2026-12-11 09:00") }.merge(attributes))
      end
    end

    test "accepting Sarah Koh's Wednesdays creates Wed 16, 23, 30 Dec and Wed 6 Jan at 7:00 pm" do
      r = accept
      assert_equal %w[2026-12-16 2026-12-23 2026-12-30 2027-01-06], r.lessons.map { _1.starts_at.in_time_zone.to_date.iso8601 }
      assert r.lessons.all? { _1.status == "confirmed" && _1.rate_cents == 8000 }
      assert r.lessons.all? { _1.starts_at.in_time_zone.strftime("%H:%M") == "19:00" && _1.created_via == "series" }
    end

    test "every lesson made knows its week, and the series is active with its lessons created 4 weeks ahead" do
      r = accept
      assert_equal r.lessons.map(&:starts_at), r.lessons.map(&:series_usual_starts_at)
      assert_equal [ "active", Date.new(2027, 1, 8) ], [ sarah_koh.reload.status, sarah_koh.lessons_created_until ]
      assert_equal [ sarah_koh, [], [] ], [ r.series, r.skipped_dates, r.declined_names ]
    end

    test "accepting Sarah Koh's Wednesdays makes her one of Daniel's students" do
      assert_not CoachStudent.exists?(coach_profile: coach, learner: sarah_koh.learner)
      accept
      assert CoachStudent.exists?(coach_profile: coach, payer: sarah_koh.payer, learner: sarah_koh.learner, joined_on: Date.new(2026, 12, 12))
    end

    test "Sarah Koh is told the series is accepted" do
      accept
      n = Notification.find_by!(user: users(:sarah_koh), kind: "series_accepted")
      assert_equal sarah_koh, n.recurring_series
    end

    test "a one-off already confirmed on Wed 23 Dec 7:00 pm: that week is skipped and the series is accepted" do
      one_off = create_confirmed(learner: :marcus, starts_at: t("2026-12-23 19:00"), ends_at: t("2026-12-23 20:00"))
      r = accept
      assert_equal [ "2026-12-23" ], r.skipped_dates
      assert Notification.exists?(user: users(:sarah_koh), kind: "week_skipped")
      assert_equal %w[2026-12-16 2026-12-30 2027-01-06], r.lessons.map { _1.starts_at.in_time_zone.to_date.iso8601 }
      assert SeriesWeek.exists?(recurring_series: sarah_koh, usual_starts_at: t("2026-12-23 19:00"), status: "skipped", reason: "taken")
      assert_equal [ "confirmed", "active" ], [ one_off.reload.status, sarah_koh.reload.status ]
    end

    test "a one-off confirmed 10 weeks out skips that week at once, and the series holds the weeks around it" do
      create_confirmed(learner: :marcus, starts_at: t("2027-02-24 18:30"), ends_at: t("2027-02-24 19:30"))
      assert_equal [ "2027-02-24" ], accept.skipped_dates
      assert_nil Series::Holds.holder(coach, t("2027-02-24 19:30"), t("2027-02-24 20:00"))
      assert_equal sarah_koh, Series::Holds.holder(coach, t("2027-03-03 19:00"), t("2027-03-03 20:00"))
    end

    test "a waiting booking 10 weeks out at the series' time is declined (every week competes)" do
      far = create_request(learner: :marcus, starts_at: t("2027-02-24 19:00"), ends_at: t("2027-02-24 20:00"))
      r = accept
      assert_equal "declined", far.reload.status
      assert_equal "another_booking_accepted", far.cancellation.reason
      assert_equal [ "Marcus Tan" ], r.declined_names
      assert Notification.exists?(user: users(:marcus), kind: "time_taken", lesson: far)
    end

    test "requests that only touch the series' time, or come before it starts, stay waiting" do
      touching = create_request(learner: :marcus, starts_at: t("2027-02-24 20:00"), ends_at: t("2027-02-24 21:00"))
      before = create_request(learner: :marcus, starts_at: t("2026-12-09 19:00"), ends_at: t("2026-12-09 20:00"),
                              created_at: t("2026-12-01 09:00"))
      accept
      assert_equal [ "waiting_for_coach", "waiting_for_coach" ], [ touching.reload.status, before.reload.status ]
    end

    test "a booking in a week skipped because a lesson is there already does not compete with the series" do
      create_confirmed(learner: :priya, starts_at: t("2026-12-23 18:30"), ends_at: t("2026-12-23 19:30"))
      next_to_it = create_request(learner: :marcus, starts_at: t("2026-12-23 19:30"), ends_at: t("2026-12-23 20:30"))
      accept
      assert_equal "waiting_for_coach", next_to_it.reload.status
    end

    test "a lesson link waiting for the student at the series' time closes; it does not skip the week" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-23 19:00"), ends_at: t("2026-12-23 20:00"),
                              status: "waiting_for_student", created_via: "payment_link")
      r = accept
      assert_equal [ "cancelled", "another_booking_accepted" ], [ link.reload.status, link.cancellation.reason ]
      assert_equal [], r.skipped_dates
      assert_includes r.lessons.map { _1.starts_at }, t("2026-12-23 19:00")
    end

    test "another series request sharing a later week is declined whole, even when the first weeks don't meet" do
      SeriesWeek.create!(recurring_series: sarah_koh, usual_starts_at: t("2026-12-23 19:00"), status: "skipped", reason: "holiday")
      marcus = other_series(starts_on: Date.new(2026, 12, 23), start_minute: 19 * 60 + 30)
      r = accept
      assert_equal "declined", marcus.reload.status
      assert_equal [ "Marcus Tan" ], r.declined_names
      n = Notification.find_by!(user: users(:marcus), kind: "time_taken", recurring_series: marcus)
      assert_equal "2026-12-30T19:30:00+08:00", n.data["starts_at"]
    end

    test "a series request on another day stays waiting" do
      thursdays = other_series(weekday: 4, starts_on: Date.new(2026, 12, 17))
      accept
      assert_equal "waiting_for_coach", thursdays.reload.status
    end

    test "a student's reschedule request to the series' time is declined; the lesson stays" do
      req = RescheduleRequest.create!(lesson: lessons(:priya_next_sunday), requested_by: users(:priya), scope: "this_lesson",
                                      new_starts_at: t("2026-12-16 19:00"), new_ends_at: t("2026-12-16 20:00"))
      assert_equal [ "Priya Lim" ], accept.declined_names
      assert_equal [ "declined", t("2026-12-13 08:00") ], [ req.reload.status, lessons(:priya_next_sunday).reload.starts_at ]
    end

    test "a booking in a week skipped for Sarah Koh's own holiday is not declined" do
      StudentHoliday.create!(learner: learners(:sarah_koh), set_by: users(:sarah_koh), starts_on: Date.new(2026, 12, 23), ends_on: Date.new(2026, 12, 23))
      booking = create_request(learner: :marcus, starts_at: t("2026-12-23 19:00"), ends_at: t("2026-12-23 20:00"))
      r = accept
      assert SeriesWeek.exists?(recurring_series: sarah_koh, usual_starts_at: t("2026-12-23 19:00"), reason: "student_holiday")
      assert_equal [ "waiting_for_coach", [] ], [ booking.reload.status, r.declined_names ]
      assert_nil booking.cancellation
      refute Notification.exists?(user: users(:marcus), kind: "time_taken")
    end

    test "a lesson link in a week skipped for Sarah Koh's own holiday stays open" do
      StudentHoliday.create!(learner: learners(:sarah_koh), set_by: users(:sarah_koh), starts_on: Date.new(2026, 12, 23), ends_on: Date.new(2026, 12, 23))
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-23 19:00"), ends_at: t("2026-12-23 20:00"),
                              status: "waiting_for_student", created_via: "payment_link")
      r = accept
      assert SeriesWeek.exists?(recurring_series: sarah_koh, usual_starts_at: t("2026-12-23 19:00"), reason: "student_holiday")
      assert_equal [ "waiting_for_student", [] ], [ link.reload.status, r.declined_names ]
      assert_nil link.cancellation
    end

    test "Sarah Koh is told the first week that happens: Wed 23 Dec when Wed 16 Dec is taken" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-16 19:00"), ends_at: t("2026-12-16 20:00"))
      accept
      n = Notification.find_by!(user: users(:sarah_koh), kind: "series_accepted")
      assert_equal [ "2026-12-23T19:00:00+08:00", [ "2026-12-16" ] ], n.data.values_at("starts_at", "skipped_dates")
    end

    test "checking other active series' holds does not query once per series or per week" do
      count_queries = lambda do |others|
        others.times do |i|
          other_series(learner: :priya, status: "active", weekday: 1 + (i % 7), start_minute: 6 * 60 + i * 30,
                       starts_on: Date.new(2027, 1, 4), lessons_created_until: nil)
        end
        count = 0
        counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
        # Without the query cache: which reads it answers depends on the order the rows happen to come in.
        ActiveRecord::Base.uncached do
          ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
            AcceptSeries.new(coach, sarah_koh, now: now).send(:held_weeks!)
          end
        end
        count
      end
      few = count_queries.call(1)
      many = count_queries.call(12)
      assert_operator many, :<=, few
      assert_operator many, :<=, 8
    end

    test "after accepting, the Wednesday 7:00 pm is held 10 weeks out" do
      accept
      assert_equal sarah_koh, Series::Holds.holder(coach, t("2027-02-24 19:00"), t("2027-02-24 20:00"))
    end

    test "a week in the coach's holiday is skipped, not refused, and not listed as taken" do
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2026, 12, 30), ends_on: Date.new(2026, 12, 30), set_at: now)
      r = accept
      assert_equal [], r.skipped_dates
      assert SeriesWeek.exists?(recurring_series: sarah_koh, usual_starts_at: t("2026-12-30 19:00"), reason: "holiday")
      told = Notification.where(user: users(:sarah_koh), kind: "week_skipped")
      assert_equal [ [ "holiday", "2026-12-30" ] ], told.map { [ _1.data["reason"], _1.data["usual_date"] ] }
      assert_equal sarah_koh, told.first.recurring_series
      assert_equal %w[2026-12-16 2026-12-23 2027-01-06], r.lessons.map { _1.starts_at.in_time_zone.to_date.iso8601 }
    end

    test "another active series holding the time in a later week refuses the accept, naming it, and changes nothing" do
      other_series(status: "active", starts_on: Date.new(2027, 1, 13), lessons_created_until: nil)
      assert_no_difference([ "Lesson.count", "SeriesWeek.count", "Notification.count" ]) do
        e = refusal
        assert_equal "held_by_series", e.code
        assert_equal "Marcus Tan has a weekly lesson at this time, Wednesdays at 7:00 pm. Another weekly lesson or class can't take it " \
                 "unless you move or cancel Marcus's weekly lesson first.", e.message
      end
      assert_equal "waiting_for_coach", sarah_koh.reload.status
    end

    # Marcus's Wednesdays 8:00 pm from 13 Jan, moved to 7:00 pm for Wed 20 Jan - Wed 3 Feb (a confirmed move).
    def marcus_moved_onto_7pm(until_on: Date.new(2027, 2, 3))
      other = other_series(status: "active", starts_on: Date.new(2027, 1, 13), start_minute: 20 * 60, lessons_created_until: nil)
      SeriesPeriod.create!(recurring_series: other, from_on: Date.new(2027, 1, 20), until_on: until_on, offset_minutes: -60)
      other
    end

    test "another series moved onto the time for a period: accepted, those weeks skipped and their dates told" do
      marcus_moved_onto_7pm
      r = accept
      assert_equal [ "active", %w[2027-01-20 2027-01-27 2027-02-03] ], [ r.series.status, r.skipped_dates ]
      assert_equal 3, SeriesWeek.where(recurring_series: sarah_koh, status: "skipped", reason: "taken").count
      n = Notification.find_by!(user: users(:sarah_koh), kind: "series_accepted")
      assert_equal [ "2026-12-16T19:00:00+08:00", %w[2027-01-20 2027-01-27 2027-02-03] ], n.data.values_at("starts_at", "skipped_dates")
      assert_equal sarah_koh, Series::Holds.holder(coach, t("2027-02-10 19:00"), t("2027-02-10 20:00"))
    end

    test "the weeks skipped for the other series are never created; the week after its period is" do
      marcus_moved_onto_7pm
      accept
      made = Series::Extend.new(sarah_koh.reload, now: t("2027-01-20 03:17")).call
      assert_equal %w[2027-02-10], made.map { _1.starts_at.in_time_zone.to_date.iso8601 }
      refute Lesson.exists?(recurring_series: sarah_koh, starts_at: [ t("2027-01-20 19:00"), t("2027-01-27 19:00"), t("2027-02-03 19:00") ])
    end

    test "another series moved onto the time for good still refuses the accept" do
      marcus_moved_onto_7pm(until_on: nil)
      assert_no_difference([ "Lesson.count", "SeriesWeek.count", "Notification.count" ]) do
        assert_equal "held_by_series", refusal.code
      end
      assert_equal "waiting_for_coach", sarah_koh.reload.status
    end

    test "a move of the other series that is still waiting for an answer holds no time" do
      other = other_series(status: "active", starts_on: Date.new(2026, 12, 16), start_minute: 20 * 60, lessons_created_until: nil)
      first = Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: other.learner, payer: other.payer, recurring_series: other,
                             series_usual_starts_at: t("2026-12-16 20:00"), starts_at: t("2026-12-16 20:00"), ends_at: t("2026-12-16 21:00"),
                             status: "confirmed", created_via: "series", rate_cents: 8000, cancellation_window_hours: 24)
      RescheduleRequest.create!(lesson: first, requested_by: other.payer, scope: "all_later",
                                new_starts_at: t("2026-12-16 19:00"), new_ends_at: t("2026-12-16 20:00"))
      r = accept
      assert_equal [ "active", [] ], [ r.series.status, r.skipped_dates ]
    end

    test "an active series at another time does not refuse it" do
      other_series(status: "active", starts_on: Date.new(2027, 1, 13), start_minute: 20 * 60, lessons_created_until: nil)
      assert_equal "active", accept.series.status
    end

    test "test_too_late_to_accept: at the first lesson's deadline, 6:00 pm Wed 16 Dec" do
      assert_equal t("2026-12-16 18:00"), sarah_koh.answer_by
      assert_equal "too_late", refusal(at: t("2026-12-16 18:00")).code
      assert_equal "active", accept(at: t("2026-12-16 17:59")).series.status
    end

    test "a series asked for inside the hour can be answered until its first start" do
      sarah_koh.update!(created_at: t("2026-12-16 18:30"))
      assert_equal t("2026-12-16 19:00"), sarah_koh.answer_by
    end

    test "a series that isn't waiting is refused" do
      assert_equal "not_waiting", refusal(recurring_series(:ravi_mondays)).code
    end

    test "test_second_call_changes_nothing" do
      accept
      assert_no_difference([ "Lesson.count", "SeriesWeek.count", "Notification.count", "Cancellation.count" ]) do
        assert_equal "not_waiting", refusal.code
      end
    end
  end
end
