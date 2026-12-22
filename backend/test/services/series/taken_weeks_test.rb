require "test_helper"

module Series
  class TakenWeeksTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def chloe = recurring_series(:chloe_saturdays)

    # Chloe's Saturdays 11:00 am moved to Sundays 9:00 am (+22 h) from Sat 12 Dec.
    def taken(offset_minutes: 22 * 60, until_on: Date.new(2027, 1, 2), from_lesson: lessons(:chloe_today))
      TakenWeeks.call(from_lesson.recurring_series, from_lesson: from_lesson, offset_minutes: offset_minutes, until_on: until_on, now: now)
    end

    test "a confirmed lesson at a week's new time makes that week taken, known by its usual date" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      assert_equal [ Date.new(2026, 12, 19) ], taken
    end

    test "nothing at the new times: no taken week" do
      assert_empty taken
    end

    test "a lesson link waiting for the student takes the week; a cancelled lesson or a waiting request does not" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"), status: "waiting_for_student")
      create_confirmed(learner: :priya, starts_at: t("2027-01-03 09:00"), ends_at: t("2027-01-03 10:00"), status: "cancelled")
      create_request(learner: :alex, starts_at: t("2027-01-03 09:30"), ends_at: t("2027-01-03 10:30"))
      assert_equal [ Date.new(2026, 12, 19) ], taken
    end

    test "a holiday or Google Calendar busy time at the new time takes the week" do
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2027, 1, 3), ends_on: Date.new(2027, 1, 3), set_at: now)
      CalendarBusyBlock.create!(calendar_connection: calendar_connections(:daniel), starts_at: t("2026-12-20 08:30"), ends_at: t("2026-12-20 09:15"))
      assert_equal [ Date.new(2026, 12, 19), Date.new(2027, 1, 2) ], taken
    end

    test "a busy time that began days before, and a lesson that runs past midnight, take the week" do
      CalendarBusyBlock.create!(calendar_connection: calendar_connections(:daniel), starts_at: t("2026-12-17 08:30"), ends_at: t("2026-12-21 09:15"))
      create_confirmed(learner: :marcus, starts_at: t("2027-01-02 23:30"), ends_at: t("2027-01-03 00:30"))
      assert_equal [ Date.new(2026, 12, 19) ], taken
      assert_equal [ Date.new(2026, 12, 19), Date.new(2027, 1, 2) ], taken(offset_minutes: 12 * 60 + 30)   # Saturdays 11:30 pm
      assert_equal [ Date.new(2026, 12, 19), Date.new(2027, 1, 2) ], taken(offset_minutes: 13 * 60)        # Sundays, midnight
    end

    test "a group class with a student in it takes the week; an empty one-off class doesn't" do
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-20 09:00"),
                                       ends_at: t("2026-12-20 10:00"), location_name: "Kallang Tennis Centre", capacity: 4,
                                       min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      assert_empty taken
      GroupClassPlace.create!(group_class: group_class, learner: learners(:marcus), payer: users(:marcus))
      assert_equal [ Date.new(2026, 12, 19) ], taken
    end

    test "a time that only touches the new time does not take it" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 08:00"), ends_at: t("2026-12-20 09:00"))
      assert_empty taken
    end

    test "a week already skipped (the holiday's Sat 26 Dec) is left out, though its new time is in the holiday" do
      refute_includes taken, Date.new(2026, 12, 26)
    end

    test "a week moved on its own is left out" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      SeriesWeek.create!(recurring_series: chloe, usual_starts_at: t("2026-12-19 11:00"), status: "moved", reason: "coach_choice",
                         starts_at: t("2026-12-19 16:00"), ends_at: t("2026-12-19 17:00"), lesson: lessons(:chloe_dec_19))
      assert_empty taken
    end

    test "the series' own lessons don't take its weeks" do
      assert_empty taken(offset_minutes: 30)   # Sat 11:30 am overlaps Chloe's own 11:00 lessons, which move too
    end

    test "a week shifted to near a week later meets the series' first week after the period (review 5)" do
      offset = SeriesPeriod::MAX_OFFSET_MINUTES - 29   # Sat 11:00 am to the next Sat 10:30 am
      assert_equal [ Date.new(2026, 12, 19), Date.new(2027, 1, 2) ], taken(offset_minutes: offset)   # Sat 26 Dec: the holiday; Sat 9 Jan 11:00 am stays
      assert_equal [ Date.new(2026, 12, 19) ], taken(offset_minutes: offset, until_on: nil)   # for good, Sat 9 Jan moves too
    end

    test "the series' own lessons that don't move with the change still take a week" do
      SeriesWeek.create!(recurring_series: chloe, usual_starts_at: t("2027-01-02 11:00"), status: "moved", reason: "coach_choice",
                         starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"), lesson: lessons(:chloe_jan_2))
      lessons(:chloe_jan_2).move_to!(t("2026-12-20 09:00"), t("2026-12-20 10:00"))
      assert_equal [ Date.new(2026, 12, 19) ], taken   # Sun 20 Dec 9:00 am is Sat 2 Jan's lesson, moved on its own, which stays
    end

    test "this lesson's own week is not listed: the picker's slot shows it" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 10:00"))
      assert_empty taken
    end

    test "a period covers its weeks to the until date only" do
      create_confirmed(learner: :marcus, starts_at: t("2027-01-03 09:00"), ends_at: t("2027-01-03 10:00"))
      assert_empty taken(until_on: Date.new(2026, 12, 26))
      assert_equal [ Date.new(2027, 1, 2) ], taken(until_on: Date.new(2027, 1, 2))
    end

    test "for all later, weeks beyond the created ones up to the last thing in the diary" do
      create_confirmed(learner: :marcus, starts_at: t("2027-02-07 09:00"), ends_at: t("2027-02-07 10:00"))
      assert_equal [ Date.new(2027, 2, 6) ], taken(until_on: nil)
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2027, 6, 13), ends_on: Date.new(2027, 6, 14), set_at: now)
      assert_equal [ Date.new(2027, 2, 6), Date.new(2027, 6, 12) ], taken(until_on: nil)
    end

    test "dates are Singapore dates, also when the new time is before 8:00 am (the day before in UTC)" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 07:00"), ends_at: t("2026-12-20 08:00"))
      assert_equal [ Date.new(2026, 12, 19) ], taken(offset_minutes: 20 * 60)   # Sun 7:00 am
    end

    test "a negative offset: Saturdays to the Thursday before" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-31 17:00"), ends_at: t("2026-12-31 18:00"))
      assert_equal [ Date.new(2027, 1, 2) ], taken(offset_minutes: -(42 * 60), from_lesson: lessons(:chloe_dec_19))
    end

    test "another series' lessons take the week; its hold beyond its created weeks is held_by, not a taken week" do
      lessons(:ravi_nair_dec_14).update!(status: "cancelled")
      weeks = TakenWeeks.new(chloe, from_lesson: lessons(:chloe_today), until_on: Date.new(2027, 1, 2), now: now)
      offset = (t("2026-12-14 19:00") - t("2026-12-12 11:00")) / 60
      assert_equal [ Date.new(2026, 12, 19) ], weeks.for_offset(offset)   # Ravi's Mon 21 Dec lesson
      assert_equal recurring_series(:ravi_mondays), weeks.held_by(offset)   # Mon 4 Jan, not created yet
      assert_nil TakenWeeks.new(chloe, from_lesson: lessons(:chloe_today), until_on: Date.new(2026, 12, 26), now: now).held_by(offset)
    end

    test "the weeks are read with a fixed number of queries, however many weeks and offsets" do
      short = queries { TakenWeeks.new(chloe, from_lesson: lessons(:chloe_today), until_on: Date.new(2026, 12, 19), now: now).for_offset(60) }
      long = queries do
        weeks = TakenWeeks.new(chloe, from_lesson: lessons(:chloe_today), until_on: Date.new(2027, 6, 5), now: now)
        [ 60, 120, 22 * 60 ].each { weeks.for_offset(_1) && weeks.held_by(_1) }
      end
      assert_equal short, long
      assert_operator long, :<=, 15
    end

    private

    def queries(&block)
      lessons(:chloe_today).reload
      chloe.reload
      count = 0
      counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
      # Without the query cache: which reads it answers depends on the order the rows happen to come in.
      ActiveRecord::Base.uncached { ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block) }
      count
    end
  end
end
