require "test_helper"

module Waivers
  class SetTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026 8:45 am: Marcus 9:00 am today; Priya Sun 13 Dec 8:00 am; James Wong's late
    # cancellation is fixture data.
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def waive(fixture, minutes, now: self.now)
      Set.new(coach, lessons(fixture), minutes: minutes, now: now).call
    end

    def waive_error(fixture, minutes, now: self.now)
      assert_raises(::Requests::Refused) { waive(fixture, minutes, now: now) }.code
    end

    def cancel(fixture, reason)
      Lessons::CancelByCoach.new(coach, lessons(fixture), reason: reason, scope: "this_lesson", now: now).call
    end

    test "waiving 35 min of James Wong's late cancellation" do
      waived = waive(:james_wong_cancelled, 35)
      assert_equal cancellations(:james_wong_late), waived
      assert_equal 35, cancellations(:james_wong_late).reload.credit_back_minutes
      assert_equal [ now, users(:daniel) ], waived.values_at(:waived_at, :waived_by)
    end

    test "waiving all of it leaves Daniel's earnings alone" do
      before = Coach::HomeSummary.new(coach, now: now).call.dig(:month, :earned_cents)
      waive(:james_wong_cancelled, 60)
      assert_equal before, Coach::HomeSummary.new(coach, now: now).call.dig(:month, :earned_cents)
    end

    test "an amount that is not a step is refused" do
      [ 0, 6, 65, nil, -5 ].each { |m| assert_equal "invalid_amount", waive_error(:james_wong_cancelled, m) }
      assert_nil cancellations(:james_wong_late).reload.waived_minutes
    end

    test "the student asked inside the window can be waived; weather cannot" do
      cancel(:priya_next_sunday, "student_asked")
      assert_equal 60, waive(:priya_next_sunday, 60).credit_back_minutes
      cancel(:marcus_today, "weather")
      assert_equal "not_waivable", waive_error(:marcus_today, 5)
    end

    test "a lesson with nothing to waive is not waivable" do
      assert_equal "not_waivable", waive_error(:marcus_today, 5)
    end

    test "the coach can waive again or change the amount, up or down" do
      [ 35, 50, 10 ].each { waive(:james_wong_cancelled, _1) }
      assert_equal 10, cancellations(:james_wong_late).reload.waived_minutes
      assert_equal [ 50, 10 ], Notification.where(kind: "cancellation_waived").order(:created_at).last.data.values_at("previous_minutes", "minutes")
      assert_equal [ nil, 35, 50 ], Notification.where(kind: "cancellation_waived").order(:created_at).map { _1.data["previous_minutes"] }
    end

    test "the payer is told" do
      waive(:james_wong_cancelled, 35)
      n = Notification.find_by!(kind: "cancellation_waived")
      assert_equal [ lessons(:james_wong_cancelled).payer, lessons(:james_wong_cancelled), { "minutes" => 35, "previous_minutes" => nil } ],
                   [ n.user, n.lesson, n.data ]
    end

    test "test_total_back_never_exceeds_lesson" do
      Weather::Report.new(coach, lessons(:marcus_today), stopped_at: t("2026-12-12 09:20"), now: t("2026-12-12 09:25")).call
      later = t("2026-12-12 09:30")
      assert_equal "invalid_amount", waive_error(:marcus_today, 35, now: later) # only 30 min were played
      waive(:marcus_today, 30, now: later)
      assert_equal 60, lessons(:marcus_today).weather_report.reload.credit_back_minutes
      assert Notification.exists?(user: users(:marcus), kind: "weather_waived")
    end

    test "no change after 2 weeks past the lesson's end" do
      ends = lessons(:james_wong_cancelled).ends_at
      assert_equal "not_waivable", waive_error(:james_wong_cancelled, 35, now: ends + 14.days + 60)
      assert waive(:james_wong_cancelled, 35, now: ends + 14.days)
    end

    test "test_second_call_changes_nothing" do
      2.times { waive(:james_wong_cancelled, 35) }
      assert_equal 1, Notification.where(kind: "cancellation_waived").count
    end

    test "a waiver taken back to the same amount later records nothing, a new amount stamps the date" do
      waive(:james_wong_cancelled, 35)
      waive(:james_wong_cancelled, 35, now: now + 1.day)
      assert_equal now, cancellations(:james_wong_late).reload.waived_at
      waive(:james_wong_cancelled, 40, now: now + 1.day)
      assert_equal now + 1.day, cancellations(:james_wong_late).reload.waived_at
    end
  end
end
