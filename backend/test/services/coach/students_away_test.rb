require "test_helper"

module Coach
  # "Students away" (spec, "Holiday outlook"). Sat 12 Dec 2026, 8:45 am. Ben has nothing in the sample
  # data, so every figure here is the test's own. An S$80 lesson pays the coach S$76.12.
  class StudentsAwayTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:new_coach)
    def away(period = nil) = StudentsAway.new(coach, period: period, now: now).call
    def week(page, monday) = page[:weeks].find { _1[:starts_on] == monday }
    def day(page, date) = page[:weeks].flat_map { _1[:days] }.find { _1[:date] == date }

    def lesson(starts, learner: :marcus, status: "confirmed")
      create_confirmed(learner: learner, starts_at: t(starts), ends_at: t(starts) + 1.hour, coach_profile: coach, status: status)
    end

    # A lesson a student's holiday cancelled.
    def missed(starts, inside: false, **options)
      lesson(starts, status: "cancelled", **options).tap do |made|
        Cancellation.create!(lesson: made, reason: "student_holiday", inside_window: inside, cancelled_by: made.payer, cancelled_at: now)
      end
    end

    def holiday(learner, from, to)
      StudentHoliday.create!(learner: learners(learner), starts_on: from, ends_on: to, set_by: users(learner))
    end

    # Thu 17 Dec, 6 pm.
    def make_class
      GroupClass.create!(coach_profile: coach, sport: sports(:tennis), title: "Rally", location_name: "Kallang Tennis Centre", capacity: 4,
                         rates: { "1" => 9000, "2" => 6000 }, starts_at: t("2026-12-17 18:00"), ends_at: t("2026-12-17 19:00"))
    end

    def place_in(group_class, learner, cancelled_at:, status: "cancelled")
      GroupClassPlace.create!(group_class: group_class, learner: learners(learner), payer: users(learner), status: status, cancelled_at: cancelled_at)
    end

    # Marcus, Wednesdays at 5 pm.
    def weekly
      RecurringSeries.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), weekday: 3,
                              start_minute: 1020, duration_minutes: 60, starts_on: "2026-12-16", status: "active", rate_cents: 8000)
    end

    test "nobody away" do
      page = away
      assert_equal [ "2026-12", "December 2026", nil, { key: "2027-01", label: "January 2027" } ], page.values_at(:period, :title, :earlier, :later)
      assert_equal({ label: "Lost to holidays in December", tone: "none", line: "Nothing lost", note: "No student is missing a lesson." }, page[:summary])
      assert_nil page[:quietest]
      assert_equal "2026-12-07", page[:selected], "this week"
      assert_equal %w[2026-11-30 2026-12-07 2026-12-14 2026-12-21 2026-12-28], page[:weeks].map { _1[:starts_on] }
      assert_equal [ [ "none", "None" ] ], page[:weeks].map { _1.values_at(:tone, :line) }.uniq
      assert_equal [ false, true, false, "none", 0, 0 ], day(page, "2026-11-30").values_at(:this_month, :past, :today, :tone, :level, :students)
      assert day(page, "2026-12-12")[:today]
      assert_nil week(page, "2026-12-14")[:detail][:still_on]
    end

    test "a day counts only the students who miss a lesson that day" do
      holiday(:marcus, "2026-12-16", "2026-12-20")
      holiday(:priya, "2026-12-16", "2026-12-18")
      missed("2026-12-17 17:00")
      missed("2026-12-17 19:00", learner: :priya)
      missed("2026-12-19 09:00")
      page = away
      assert_equal [ "none", 0, 0 ], day(page, "2026-12-16").values_at(:tone, :level, :students), "away, but no lesson"
      assert_equal [ "lost", 2, 2 ], day(page, "2026-12-17").values_at(:tone, :level, :students)
      assert_equal [ "lost", 1, 1 ], day(page, "2026-12-19").values_at(:tone, :level, :students)
      assert_equal [ "lost", "-S$228.36", "3 lessons, 2 students" ], page[:summary].values_at(:tone, :line, :note)
      assert_equal "2026-12-14", page[:selected]
      assert_equal({ starts_on: "2026-12-14", label: "Quietest week", line: "14 to 20 Dec" }, page[:quietest])
      shown = week(page, "2026-12-14")
      assert_equal [ "lost", "-S$228" ], shown.values_at(:tone, :line)
      assert_equal "S$228.36 less than usual", shown[:detail][:line]
      assert_equal [ [ "Marcus Tan", "-S$152.24", "2 lessons" ], [ learners(:priya).name, "-S$76.12", "1 lesson" ] ],
                   shown[:detail][:students].map { _1.values_at(:name, :line, :lessons) }
      assert_equal [ "14 to 20 Dec", "16 to 20 Dec" ], [ shown[:detail][:title], shown[:detail][:students].first[:dates] ]
      assert_equal [ "Thursday 17 December", nil ], day(page, "2026-12-17")[:detail].values_at(:title, :still_on)
    end

    test "a charged late cancellation isn't lost, and neither is a lesson cancelled for another reason" do
      holiday(:marcus, "2026-12-12", "2026-12-20")
      missed("2026-12-13 09:00", inside: true)
      Cancellation.create!(lesson: lesson("2026-12-15 09:00", status: "cancelled"), reason: "weather", inside_window: false, cancelled_at: now)
      assert_equal "none", away[:summary][:tone]
    end

    test "weekly lessons count in weeks whose lessons aren't made yet, once each" do
      series = weekly
      holiday(:marcus, "2027-02-01", "2027-02-14") # Wed 3 and 10 Feb
      page = away("2027-02")
      assert_equal [ "-S$152.24", "2 lessons, 1 student" ], page[:summary].values_at(:line, :note)
      assert_equal "2027-02-01", page[:selected], "the first of two equal weeks"
      assert_equal({ line: "S$76.12", lessons: "1 lesson" }, week(page, "2027-02-15")[:detail][:still_on])

      SeriesWeek.create!(recurring_series: series, usual_starts_at: t("2027-02-03 17:00"), status: "skipped", reason: "student_holiday")
      assert_equal "-S$152.24", away("2027-02")[:summary][:line], "a week kept as skipped is the same week"
    end

    test "what is still on, and taking the time off" do
      lesson("2026-12-07 17:00", status: "completed")
      lesson("2026-12-13 10:00")
      lesson("2026-12-14 10:00")
      page = away
      assert_equal({ line: "S$76.12", lessons: "1 lesson" }, week(page, "2026-12-07")[:detail][:still_on], "only what is to come")
      assert_equal({ label: "Take time off", from: "2026-12-12", to: "2026-12-13" }, week(page, "2026-12-07")[:detail][:take_off])
      assert_equal({ label: "Take time off", from: "2026-12-14", to: "2026-12-20" }, week(page, "2026-12-14")[:detail][:take_off])
      assert_equal({ label: "Take time off", from: "2026-12-14", to: "2026-12-14" }, day(page, "2026-12-14")[:detail][:take_off])
      assert_nil day(page, "2026-12-11")[:detail][:take_off]
      assert_nil week(page, "2026-11-30")[:detail][:take_off]
    end

    test "a class place given up for a holiday is said, and not counted" do
      group_class = make_class
      holiday(:marcus, "2026-12-16", "2026-12-20").update!(created_at: now - 1.hour)
      place = place_in(group_class, :marcus, cancelled_at: now)
      place_in(group_class, :priya, cancelled_at: now) # not away
      note = "1 group class place given up for a holiday, not counted here."
      page = away
      assert_equal [ "none", "Nothing lost", "No student is missing a lesson. #{note}" ], page[:summary].values_at(:tone, :line, :note)
      assert_equal [ "none", "Nothing lost", note ], [ day(page, "2026-12-17")[:tone], *day(page, "2026-12-17")[:detail].values_at(:line, :note) ]
      assert_equal note, week(page, "2026-12-14")[:detail][:note]
      assert_nil day(page, "2026-12-16")[:detail][:note]

      missed("2026-12-17 19:00")
      assert_equal "1 lesson, 1 student. #{note}", away[:summary][:note]

      StudentHoliday.last.update!(ends_on: "2026-12-17")
      assert_equal "1 lesson, 1 student. #{note}", away[:summary][:note], "on the holiday's last day"
      place.update!(cancelled_at: now - 2.hours)
      assert_equal "1 lesson, 1 student", away[:summary][:note], "given up before the holiday was set"
      place.update!(cancelled_at: now)
      place_in(group_class, :marcus, status: "confirmed", cancelled_at: nil)
      assert_equal "1 lesson, 1 student", away[:summary][:note], "back in the class"
    end

    test "the coach's own holiday" do
      CoachHoliday.create!(coach_profile: coach, starts_on: "2026-12-21", ends_on: "2026-12-28")
      page = away
      assert_equal [ "holiday", "Away" ], week(page, "2026-12-21").values_at(:tone, :line)
      assert_equal [ "You're on holiday.", nil ], week(page, "2026-12-21")[:detail].values_at(:note, :take_off)
      assert_equal "holiday", day(page, "2026-12-28")[:tone]
      assert_equal [ "none", "You're on holiday for 1 of these days." ], [ week(page, "2026-12-28")[:tone], week(page, "2026-12-28")[:detail][:note] ]
    end

    test "the edges: a holiday's last day, the coach's day off at the end of a week, and this week on its Sunday" do
      holiday(:marcus, "2026-12-15", "2026-12-17")
      missed("2026-12-17 17:00")
      assert_equal "15 to 17 Dec", week(away, "2026-12-14")[:detail][:students].first[:dates]
      assert_equal [ false, true ], day(away, "2026-12-12").values_at(:past, :today)

      sunday = StudentsAway.new(coach, now: t("2026-12-20 08:45")).call
      assert_equal [ "2026-12-14", "2026-12-14" ], [ sunday[:quietest][:starts_on], sunday[:selected] ]
      Cancellation.delete_all
      assert_equal "2026-12-14", StudentsAway.new(coach, now: t("2026-12-20 08:45")).call[:selected]

      # Off on Sun 20 and Mon 28 Dec: neither week can be taken off whole.
      %w[2026-12-20 2026-12-28].each { CoachHoliday.create!(coach_profile: coach, starts_on: _1, ends_on: _1) }
      page = away
      assert_equal [ nil, { label: "Take time off", from: "2026-12-21", to: "2026-12-27" }, nil ],
                   %w[2026-12-14 2026-12-21 2026-12-28].map { week(page, _1)[:detail][:take_off] }
    end

    test "this month and the 12 after it can be asked for" do
      assert_equal [ "2027-12", nil ], away("2027-12").values_at(:period, :later)
      %w[2028-01 2026-11 nonsense 2026-13].each { assert_equal "2026-12", away(_1)[:period] }
      assert_equal [ 13, { key: "2026-12", label: "December 2026" } ], [ away[:choices].size, away[:choices].first ]
    end

    test "another coach's lessons count for nothing" do
      holiday(:marcus, "2026-12-16", "2026-12-20")
      made = create_confirmed(learner: :marcus, starts_at: t("2026-12-17 17:00"), ends_at: t("2026-12-17 18:00"), status: "cancelled")
      Cancellation.create!(lesson: made, reason: "student_holiday", inside_window: false, cancelled_by: users(:marcus), cancelled_at: now)
      assert_equal "none", away[:summary][:tone]
    end
  end
end
