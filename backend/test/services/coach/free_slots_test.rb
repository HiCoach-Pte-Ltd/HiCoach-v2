require "test_helper"

module Coach
  class FreeSlotsTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def slots(date, length: 60, at: now, ignore_lesson: nil)
      FreeSlots.new(coach, date: date, length_minutes: length, now: at, ignore_lesson: ignore_lesson).call[:slots]
    end

    def slot(date, starts_at, **options)
      slots(date, **options).find { _1[:starts_at] == starts_at }
    end

    test "Sun 13 Dec: on the hour inside the Sunday hours, with Priya Lim's and Alex Tan's lessons taken" do
      result = FreeSlots.new(coach, date: Date.new(2026, 12, 13), length_minutes: 60, now: now).call
      assert_equal [ { starts_at: "2026-12-13T07:00:00+08:00", ends_at: "2026-12-13T11:00:00+08:00" } ], result[:hours]
      assert_equal [ [ "2026-12-13T07:00:00+08:00", "2026-12-13T08:00:00+08:00", "free", nil ],
                     [ "2026-12-13T08:00:00+08:00", "2026-12-13T09:00:00+08:00", "lesson", "Priya Lim" ],
                     [ "2026-12-13T09:00:00+08:00", "2026-12-13T10:00:00+08:00", "free", nil ],
                     [ "2026-12-13T10:00:00+08:00", "2026-12-13T11:00:00+08:00", "lesson", "Alex Tan" ] ],
                   result[:slots].map { _1.values_at(:starts_at, :ends_at, :state, :learner_name) }
    end

    test "a busy block takes the slot; a waiting request does not" do
      s = slots(Date.new(2026, 12, 15))
      assert_equal %w[free busy], [ s.find { _1[:starts_at] == "2026-12-15T18:00:00+08:00" }, s.find { _1[:starts_at] == "2026-12-15T19:00:00+08:00" } ].map { _1[:state] }
    end

    test "busy time counts only while the coach's calendar is connected" do
      calendar_connections(:daniel).destroy
      assert_equal "free", slot(Date.new(2026, 12, 15), "2026-12-15T19:00:00+08:00")[:state]
    end

    test "a series hold beyond the created weeks shows as that student's series" do
      assert_equal [ "series", "Ravi Nair" ], slot(Date.new(2027, 1, 18), "2027-01-18T19:00:00+08:00", at: t("2027-01-01 09:00")).values_at(:state, :learner_name)
    end

    test "a 90-minute lesson only gets slots where 90 minutes fit in the hours" do
      starts = slots(Date.new(2026, 12, 13), length: 90).map { _1[:starts_at] }
      assert_equal %w[2026-12-13T07:00:00+08:00 2026-12-13T08:00:00+08:00 2026-12-13T09:00:00+08:00], starts
      assert_equal "2026-12-13T08:30:00+08:00", slot(Date.new(2026, 12, 13), "2026-12-13T07:00:00+08:00", length: 90)[:ends_at]
    end

    test "the holiday's days have no free slot" do
      s = slots(Date.new(2026, 12, 26))
      assert_not_empty s
      assert s.all? { _1[:state] == "holiday" }
    end

    test "a day off has no hours and no slots" do
      assert_equal({ hours: [], slots: [] }, FreeSlots.new(coach, date: Date.new(2026, 12, 18), length_minutes: 60, now: now).call)
    end

    test "slots that have started are not offered" do
      assert_equal "2026-12-12T09:00:00+08:00", slots(Date.new(2026, 12, 12)).first[:starts_at]
      assert_empty slots(Date.new(2026, 12, 11))
    end

    test "the lesson being moved shows as current" do
      assert_equal [ "current", "Chloe" ], slot(Date.new(2026, 12, 12), "2026-12-12T11:00:00+08:00", ignore_lesson: lessons(:chloe_today)).values_at(:state, :learner_name)
      assert_equal [ "lesson", "Chloe" ], slot(Date.new(2026, 12, 12), "2026-12-12T11:00:00+08:00").values_at(:state, :learner_name)
    end

    test "a lesson link waiting for the student takes its slot; cancelled and declined lessons do not" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-13 07:00"), ends_at: t("2026-12-13 08:00"), status: "waiting_for_student")
      create_confirmed(learner: :priya, starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 10:00"), status: "cancelled")
      assert_equal [ "lesson", "Marcus Tan" ], slot(Date.new(2026, 12, 13), "2026-12-13T07:00:00+08:00").values_at(:state, :learner_name)
      assert_equal "free", slot(Date.new(2026, 12, 13), "2026-12-13T09:00:00+08:00")[:state]
    end

    test "a lesson that only touches the slot does not take it; a partial overlap does" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-16 07:30"), ends_at: t("2026-12-16 08:30"))
      s = slots(Date.new(2026, 12, 16))
      assert_equal %w[lesson lesson free], s.first(3).map { _1[:state] }
      assert_equal "free", slot(Date.new(2026, 12, 13), "2026-12-13T09:00:00+08:00")[:state]   # Priya Lim ends at 9:00
    end

    test "another coach's lessons, busy time and holidays take nothing" do
      assert_equal "free", slot(Date.new(2026, 12, 14), "2026-12-14T07:00:00+08:00")[:state]   # Mei's holiday and lessons that week
    end

    test "a diary read once serves several dates" do
      diary = FreeSlots::Diary.new(coach, from: Date.new(2026, 12, 13), to: Date.new(2026, 12, 19))
      assert_equal "lesson", FreeSlots.new(coach, date: Date.new(2026, 12, 13), length_minutes: 60, now: now, diary: diary).call[:slots][1][:state]
      assert_raises(ArgumentError) { FreeSlots.new(coach, date: Date.new(2026, 12, 20), length_minutes: 60, now: now, diary: diary).call }
    end
  end
end
