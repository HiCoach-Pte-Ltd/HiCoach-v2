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

    # A coach with a dozen weekly students had them worked out again for each of the 4 weeks' hundreds of starts.
    test "a weekly lesson's dates are worked out once, however many starts are checked" do
      worked_out = lambda do |last|
        calls = 0
        first = Date.new(2027, 1, 4)
        TracePoint.new(:call) { |call| calls += 1 if call.method_id == :between && call.defined_class == Series::Occurrences }.enable do
          diary = FreeSlots::Diary.new(coach, from: first, to: last)
          (first..last).each { |date| FreeSlots.new(coach, date: date, length_minutes: 60, now: now, diary: diary).starts_to_book }
        end
        calls
      end
      assert_equal RecurringSeries.where(coach_profile: coach, status: "active").count, worked_out.call(Date.new(2027, 1, 31))
    end

    test "the travel gap reaches a weekly class just after midnight, past the diary's last date" do
      friday_hours(1320, 1440)
      GroupClassSeries.create!(coach_profile: coach, sport: sports(:tennis), title: "Late", weekday: 6, start_minute: 0, duration_minutes: 60,
                               starts_on: Date.new(2026, 12, 19), capacity: 4, location_name: "Kallang")
      assert_equal %w[22:00 22:30 x23:00], starts_to_book(FRIDAY, length: 60, travel: 15)
      assert_equal %w[22:00 22:30 23:00], starts_to_book(FRIDAY, length: 60)
    end

    test "the travel gap after a lesson that ends at midnight reaches the next day, and before one that starts then" do
      friday_hours(0, 120)
      late = Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), status: "confirmed",
                                   starts_at: t("2026-12-17 23:00"), ends_at: t("2026-12-18 00:00"), rate_cents: 8000, created_via: "student_booking",
                                   cancellation_window_hours: 24, reserved_credit_minutes: 0)
      assert_equal %w[x0:00 0:15 0:30 1:00], starts_to_book(FRIDAY, length: 60, travel: 15)
      assert_equal %w[0:00 0:30 1:00], starts_to_book(FRIDAY, length: 60)

      late.update!(starts_at: t("2026-12-19 00:00"), ends_at: t("2026-12-19 01:00"))
      coach.weekly_availabilities.find_by!(weekday: 5).update!(start_minute: 1320, end_minute: 1440)
      coach.reload
      assert_equal %w[22:00 22:30 x23:00], starts_to_book(FRIDAY, length: 60, travel: 15)
    end

    # What a student sees that day for a lesson of that length (spec, "The length of a booked lesson, 11
    # Dec 2026"): the starts as "14:15", the taken ones as "x14:00", and every lesson as long as picked.
    def starts_to_book(date, length:, travel: 0)
      list = FreeSlots.new(coach, date: date, length_minutes: length, now: now, travel_minutes: travel).starts_to_book
      assert(list.all? { |from, to, _| to - from == length.minutes })
      list.map { |from, _, free| "#{'x' unless free}#{from.strftime('%-H:%M')}" }
    end

    FRIDAY = Date.new(2026, 12, 18)

    # Friday is Daniel's day off; these give him hours on Fri 18 Dec.
    def friday_hours(from, to) = coach.weekly_availabilities.create!(weekday: 5, start_minute: from, end_minute: to)

    test "starts on the hour and the half hour where the whole lesson fits: free 10:30 am to 12:00 pm (the spec's example)" do
      friday_hours(630, 720)
      assert_equal %w[10:30 11:00 11:30], starts_to_book(FRIDAY, length: 30)
      assert_equal %w[10:30 11:00], starts_to_book(FRIDAY, length: 60)
      assert_equal %w[10:30], starts_to_book(FRIDAY, length: 90)
      assert_empty starts_to_book(FRIDAY, length: 120)
    end

    test "a taken start inside the hours is listed as taken; a start that has begun isn't listed" do
      # Sun 13 Dec, hours 7:00 to 11:00 am: Priya 8:00 to 9:00, Alex 10:00 to 11:00.
      assert_equal %w[7:00 x7:30 x8:00 x8:30 9:00 x9:30 x10:00], starts_to_book(Date.new(2026, 12, 13), length: 60)
      assert_equal %w[9:00 9:30 10:00], starts_to_book(Date.new(2026, 12, 12), length: 30).first(3).map { _1.delete("x") }, "now is 8:45 am"
    end

    # Fri 18 Dec, hours 1:00 to 5:00 pm, a lesson from 1:00 to 2:00 pm, 15 minutes of travel.
    test "after a lesson the first start after the travel gap is offered too, and the lesson keeps its length (the spec's 2:15 example)" do
      friday_hours(780, 1020)
      create_confirmed(learner: :marcus, starts_at: t("2026-12-18 13:00"), ends_at: t("2026-12-18 14:00"))
      assert_equal %w[x13:00 x13:30 x14:00 14:15 14:30 15:00 15:30 16:00], starts_to_book(FRIDAY, length: 60, travel: 15)
      assert_equal %w[x13:00 x13:30 14:00 14:30 15:00 15:30 16:00], starts_to_book(FRIDAY, length: 60), "no travel time, no extra start"
    end

    test "a start whose lesson and the travel after it don't fit before the next lesson can't be picked (the spec's 2:15 to 2:45 example)" do
      friday_hours(780, 1020)
      create_confirmed(learner: :marcus, starts_at: t("2026-12-18 13:00"), ends_at: t("2026-12-18 14:00"))
      create_confirmed(learner: :priya, starts_at: t("2026-12-18 15:00"), ends_at: t("2026-12-18 16:00"))
      assert_equal %w[x13:00 x13:30 x14:00 x14:30 x15:00 x15:30 x16:00], starts_to_book(FRIDAY, length: 60, travel: 15), "1 h can't be had from 2:15"
      assert_equal %w[x13:00 x13:30 x14:00 14:15 x14:30 x15:00 x15:30 x16:00 16:15 16:30], starts_to_book(FRIDAY, length: 30, travel: 15)
    end

    test "a weekly lesson not made yet leaves the gap too; Google Calendar busy time doesn't" do
      # Ravi's Mondays at 7:00 pm, made to 28 Dec; Daniel's Monday evening is 5:00 to 9:00 pm.
      assert_equal %w[17:00 17:30 18:00 x18:30 x19:00 x19:30 x20:00 20:15 20:30],
                   starts_to_book(Date.new(2027, 1, 18), length: 30, travel: 15).drop(6)
      # Busy from 7:00 pm on Tue 15 Dec.
      assert_equal %w[17:00 17:30 18:00 x18:30 x19:00 x19:30 x20:00], starts_to_book(Date.new(2026, 12, 15), length: 60, travel: 15)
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
