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

    # A 90-minute lesson on Sat 19 Dec, 8:00 to 9:30 am (Saturday hours 7:00 am to 12:00 pm).
    def ninety_minutes = create_confirmed(learner: :marcus, starts_at: t("2026-12-19 08:00"), ends_at: t("2026-12-19 09:30"))

    test "the lesson being moved frees its own time: an hour earlier or later is offered" do
      lesson = ninety_minutes
      s = slots(Date.new(2026, 12, 19), length: 90, ignore_lesson: lesson)
      assert_equal [ [ "2026-12-19T07:00:00+08:00", "free" ], [ "2026-12-19T08:00:00+08:00", "current" ],
                     [ "2026-12-19T09:00:00+08:00", "free" ] ],
                   s.first(3).map { _1.values_at(:starts_at, :state) }
      assert_equal "Marcus Tan", s[1][:learner_name]
    end

    test "the lesson being moved takes only its exact time for free?" do
      lesson = ninety_minutes
      assert free?(t("2026-12-19 07:00"), t("2026-12-19 08:30"), ignore_lesson: lesson)
      assert free?(t("2026-12-19 08:30"), t("2026-12-19 10:00"), ignore_lesson: lesson)
      refute free?(t("2026-12-19 08:00"), t("2026-12-19 09:30"), ignore_lesson: lesson)
      refute free?(t("2026-12-19 07:00"), t("2026-12-19 08:30"))   # not moving it: the lesson takes its time
    end

    test "another lesson still takes a slot the moved lesson also overlaps" do
      lesson = ninety_minutes
      create_confirmed(learner: :priya, starts_at: t("2026-12-19 10:00"), ends_at: t("2026-12-19 11:00"))
      assert_equal [ "lesson", "Priya Lim" ], slot(Date.new(2026, 12, 19), "2026-12-19T09:00:00+08:00", length: 90, ignore_lesson: lesson).values_at(:state, :learner_name)
    end

    test "moving a 90-minute lesson an hour either way can be sent and is suggested" do
      lesson = ninety_minutes
      assert RescheduleOptions.offered?(coach, lesson, t("2026-12-19 07:00"), now: now)
      assert RescheduleOptions.offered?(coach, lesson, t("2026-12-19 09:00"), now: now)
      refute RescheduleOptions.offered?(coach, lesson, t("2026-12-19 08:00"), now: now)
      s = Suggestions::OtherTimes.new(coach, starts_at: t("2026-12-19 08:00"), ends_at: t("2026-12-19 09:30"),
                                             dates: [ Date.new(2026, 12, 19) ], now: now, ignore_lesson: lesson).call
      assert_equal [ t("2026-12-19 07:00"), t("2026-12-19 09:00") ], s.map(&:starts_at).first(2)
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

    # What a student can book that day, as "8:15-9:00".
    def hours_to_book(date, travel:)
      FreeSlots.new(coach, date: date, length_minutes: 60, now: now, travel_minutes: travel).hours_to_book
               .map { |from, to| [ from, to ].map { _1.in_time_zone.strftime("%-H:%M") }.join("-") }
    end

    # Sat 19 Dec: hours 7:00 am to 12:00 pm and 4:00 to 7:00 pm, Chloe's lesson at 11:00.
    EVENING = %w[16:00-17:00 17:00-18:00 18:00-19:00].freeze

    test "the travel gap shortens the hour after a lesson and the hour before the next (the spec's example)" do
      saturday = Date.new(2026, 12, 19)
      create_confirmed(learner: :marcus, starts_at: t("2026-12-19 07:00"), ends_at: t("2026-12-19 08:00"))
      assert_equal %w[8:15-9:00 9:00-10:00 10:00-10:45] + EVENING, hours_to_book(saturday, travel: 15)

      create_confirmed(learner: :priya, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
      assert_equal %w[8:15-8:45 10:15-10:45] + EVENING, hours_to_book(saturday, travel: 15)
      assert_equal EVENING, hours_to_book(saturday, travel: 20), "20 minutes are left, under the shortest time"
      assert_equal %w[8:00-9:00 10:00-11:00] + EVENING, hours_to_book(saturday, travel: 0)
    end

    test "a weekly lesson not made yet leaves the gap too; Google Calendar busy time doesn't" do
      # Ravi's Mondays at 7:00 pm, made to 28 Dec.
      assert_equal %w[7:00-8:00 8:00-9:00 9:00-10:00 17:00-18:00 18:00-18:45 20:15-21:00], hours_to_book(Date.new(2027, 1, 18), travel: 15)
      # Busy from 7:00 pm on Tue 15 Dec.
      assert_equal %w[17:00-18:00 18:00-19:00], hours_to_book(Date.new(2026, 12, 15), travel: 15)
    end

    test "a slot too close to a lesson is the travel gap's, except for the lesson being moved" do
      saturday = Date.new(2026, 12, 19)
      states = ->(**options) { FreeSlots.new(coach, date: saturday, length_minutes: 60, now: now, travel_minutes: 15, **options).call[:slots].map { _1[:state] } }
      assert_equal %w[free free free travel lesson free free free], states.call
      assert_equal %w[free free free free current free free free], states.call(ignore_lesson: lessons(:chloe_dec_19))
      assert_equal %w[free free free free lesson free free free], slots(saturday).map { _1[:state] }
      travel = FreeSlots.new(coach, date: saturday, length_minutes: 60, now: now, travel_minutes: 15)
      assert travel.free?(t("2026-12-19 09:45"), t("2026-12-19 10:45"))
      refute travel.free?(t("2026-12-19 09:50"), t("2026-12-19 10:50"))
    end

    def free?(starts_at, ends_at, date: starts_at.in_time_zone.to_date, at: now, ignore_lesson: nil)
      FreeSlots.new(coach, date: date, length_minutes: 60, now: at, ignore_lesson: ignore_lesson).free?(starts_at, ends_at)
    end

    test "free? works at any minute" do
      slots = FreeSlots.new(coach, date: Date.new(2026, 12, 13), length_minutes: 60, now: now)
      assert slots.free?(t("2026-12-13 07:00"), t("2026-12-13 07:45"))
      refute slots.free?(t("2026-12-13 09:30"), t("2026-12-13 10:30"))   # Alex Tan at 10:00
    end

    test "free? only inside one block of the weekly hours" do
      assert free?(t("2026-12-14 07:15"), t("2026-12-14 10:00"))
      refute free?(t("2026-12-14 06:30"), t("2026-12-14 07:30"))   # before the hours
      refute free?(t("2026-12-14 09:30"), t("2026-12-14 10:30"))   # past the morning block
      refute free?(t("2026-12-14 09:00"), t("2026-12-14 18:00"))   # across two blocks
      refute free?(t("2026-12-18 18:00"), t("2026-12-18 19:00"))   # a day off
    end

    test "free? follows what takes a slot: lessons, series holds, busy time, holidays, the lesson being moved" do
      assert free?(t("2026-12-13 09:00"), t("2026-12-13 10:00"))   # touches Priya Lim and Alex Tan
      refute free?(t("2026-12-13 08:59"), t("2026-12-13 09:59"))
      refute free?(t("2027-01-18 19:30"), t("2027-01-18 20:00"), at: t("2027-01-01 09:00"))   # Ravi Nair's series
      refute free?(t("2026-12-15 18:30"), t("2026-12-15 19:30"))   # busy from 7:00 pm
      assert free?(t("2026-12-15 18:00"), t("2026-12-15 19:00"))   # two requests wait for that time
      refute free?(t("2026-12-26 08:00"), t("2026-12-26 09:00"))   # the holiday
      refute free?(t("2026-12-19 11:00"), t("2026-12-19 12:00"), ignore_lesson: lessons(:chloe_dec_19))
    end

    test "free? never offers a time that has started, nor an empty one" do
      refute free?(t("2026-12-12 08:30"), t("2026-12-12 09:00"))
      refute free?(t("2026-12-12 08:45"), t("2026-12-12 09:00"))
      assert free?(t("2026-12-12 08:50"), t("2026-12-12 09:00"))
      refute free?(t("2026-12-13 07:00"), t("2026-12-13 07:00"))
    end

    test "free? is for the date the slots are for" do
      assert_raises(ArgumentError) { free?(t("2026-12-14 07:00"), t("2026-12-14 08:00"), date: Date.new(2026, 12, 13)) }
    end
  end
end
