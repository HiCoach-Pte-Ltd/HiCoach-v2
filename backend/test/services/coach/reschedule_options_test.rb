require "test_helper"

module Coach
  class RescheduleOptionsTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def options_for(fixture, from: nil, scope: "this_lesson", at: now)
      lesson = fixture.is_a?(Lesson) ? fixture : lessons(fixture)
      RescheduleOptions.new(coach, lesson, from: from, scope: scope, now: at).call
    end

    def refusal(fixture, **options)
      assert_raises(::Requests::Refused) { options_for(fixture, **options) }
    end

    test "Sun 13 Dec for Chloe's lesson, as the Reschedule-pick board" do
      result = options_for(:chloe_today, from: Date.new(2026, 12, 13))
      day = result[:days].first
      assert_equal [ "2026-12-13", false ], day.values_at(:date, :day_off)
      assert_equal [ [ "free", nil ], [ "lesson", "Priya Lim" ], [ "free", nil ], [ "lesson", "Alex Tan" ] ], day[:slots].map { _1.values_at(:state, :learner_name) }
      assert_equal [ "this_lesson", "The weekly lesson stays on Saturdays at 11:00 am.", nil ], result.values_at(:scope, :scope_line, :next_free_date)
      assert_equal lessons(:chloe_today).id, result.dig(:lesson, :id)
    end

    test "seven days from the date asked for; Friday is a day off" do
      days = options_for(:chloe_today, from: Date.new(2026, 12, 13))[:days]
      assert_equal (Date.new(2026, 12, 13)..Date.new(2026, 12, 19)).map(&:iso8601), days.map { _1[:date] }
      friday = days.find { _1[:date] == "2026-12-18" }
      assert_equal [ true, [], [] ], friday.values_at(:day_off, :hours, :slots)
    end

    test "from defaults to today, and today's slots that have started are left out" do
      day = options_for(:chloe_today)[:days].first
      assert_equal "2026-12-12", day[:date]
      assert_equal "2026-12-12T09:00:00+08:00", day[:slots].first[:starts_at]
      assert_equal [ "current", "Chloe" ], day[:slots].find { _1[:starts_at] == "2026-12-12T11:00:00+08:00" }.values_at(:state, :learner_name)
    end

    test "the picker opens on the lesson's own week, counting weeks from today" do
      opens = ->(starts_at, at: now) do
        lesson = create_confirmed(learner: :marcus, starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour)
        options_for(lesson, at: at)[:days].map { _1[:date] }.values_at(0, -1)
      end
      assert_equal %w[2026-12-12 2026-12-18], opens.("2026-12-14 07:00")
      assert_equal %w[2026-12-19 2026-12-25], opens.("2026-12-21 07:00")
      assert_equal %w[2027-01-02 2027-01-08], opens.("2027-01-08 14:00")
      # Later than the picker goes: its last week.
      assert_equal %w[2027-01-08 2027-01-14], opens.("2027-02-20 14:00")
    end

    test "a one-off lesson has no scope line" do
      assert_nil options_for(:priya_next_sunday)[:scope_line]
    end

    test "a 90-minute lesson gets 90-minute slots" do
      long = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:30"))
      slot = options_for(long, from: Date.new(2026, 12, 13))[:days].first[:slots].first
      assert_equal [ "2026-12-13T07:00:00+08:00", "2026-12-13T08:30:00+08:00" ], slot.values_at(:starts_at, :ends_at)
    end

    test "a week with no free slot names the next free date" do
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2026, 12, 28), ends_on: Date.new(2026, 12, 30))
      assert_equal "2026-12-31", options_for(:chloe_today, from: Date.new(2026, 12, 24))[:next_free_date]
    end

    test "no next free date in the 4 weeks is null" do
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2026, 12, 28), ends_on: Date.new(2027, 2, 28))
      result = options_for(:chloe_today, from: Date.new(2026, 12, 24))
      assert_nil result[:next_free_date]
    end

    test "from may be any offered date; the page then ends on the last offered date at the latest" do
      assert_equal "2027-01-08", options_for(:chloe_today, from: Date.new(2027, 1, 8))[:days].first[:date]
      days = options_for(:chloe_today, from: Date.new(2027, 1, 14))[:days]   # today + 33, the last offered date
      assert_equal (Date.new(2027, 1, 8)..Date.new(2027, 1, 14)).map(&:iso8601), days.map { _1[:date] }
      assert_equal "invalid_date", refusal(:chloe_today, from: Date.new(2027, 1, 15)).code
      assert_equal "invalid_date", refusal(:chloe_today, from: Date.new(2026, 12, 11)).code
      assert_equal "Pick a date the picker shows.", refusal(:chloe_today, from: Date.new(2027, 1, 15)).message
    end

    test "following next_free_date always works and shows that date" do
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2027, 1, 2), ends_on: Date.new(2027, 1, 9))
      first = options_for(:chloe_today, from: Date.new(2027, 1, 2))
      assert_equal "2027-01-10", first[:next_free_date]
      days = options_for(:chloe_today, from: Date.new(2027, 1, 10))[:days]
      assert_includes days.map { _1[:date] }, "2027-01-10"
      assert days.find { _1[:date] == "2027-01-10" }[:slots].any? { _1[:state] == "free" }
    end

    test "a lesson with a reschedule waiting is refused, as sending would be" do
      assert_equal "reschedule_waiting", refusal(:alex_next_sunday).code
    end

    test "the sentences the picker shows come with it" do
      result = options_for(:chloe_today, from: Date.new(2026, 12, 13))
      assert_equal "Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson stays on Sat 12 Dec, 11:00 am.", result[:pending_line]
      sunday = result[:days].first
      assert_equal "Your Sunday hours: 7:00 am – 11:00 am", sunday[:hours_line]
      assert_equal [ [ "Send Sun 13 Dec, 7:00 am to Lisa", nil ], [ nil, "Priya Lim" ], [ "Send Sun 13 Dec, 9:00 am to Lisa", nil ], [ nil, "Alex Tan" ] ],
                   sunday[:slots].map { _1.values_at(:button, :line) }
      assert_nil sunday[:no_free_line]
      assert_nil sunday[:next_free]
      monday = result[:days][1]
      assert_equal "Your Monday hours: 7:00 am – 10:00 am and 5:00 pm – 9:00 pm", monday[:hours_line]
      friday = result[:days].find { _1[:date] == "2026-12-18" }
      assert_equal [ nil, nil, nil ], friday.values_at(:hours_line, :no_free_line, :next_free)
    end

    test "the lesson's length for the day heading" do
      assert_equal "1-hour lessons", options_for(:chloe_today, from: Date.new(2026, 12, 13))[:length_line]
      ninety = create_confirmed(learner: :marcus, starts_at: t("2026-12-15 07:00"), ends_at: t("2026-12-15 08:30"))
      assert_equal "90-minute lessons", options_for(ninety)[:length_line]
      two = create_confirmed(learner: :marcus, starts_at: t("2026-12-16 07:00"), ends_at: t("2026-12-16 09:00"))
      assert_equal "2-hour lessons", options_for(two)[:length_line]
    end

    test "a one-off lesson paid by its learner reads with the learner's first name" do
      assert_equal "Priya gets the new time to accept. Until Priya accepts, the lesson stays on Sun 13 Dec, 8:00 am.",
                   options_for(:priya_next_sunday)[:pending_line]
    end

    test "a held slot reads as that student's series" do
      lesson = create_confirmed(learner: :marcus, starts_at: t("2027-01-05 17:00"), ends_at: t("2027-01-05 18:00"))
      monday = options_for(lesson, from: Date.new(2027, 1, 4), at: t("2027-01-01 09:00"))[:days].first
      slot = monday[:slots].find { _1[:starts_at] == "2027-01-04T19:00:00+08:00" }
      assert_equal [ "series", "Ravi Nair's weekly lesson", nil ], slot.values_at(:state, :line, :button)
    end

    test "a day with hours but no free time says so and names the next free day" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-13 07:00"), ends_at: t("2026-12-13 08:00"))
      create_confirmed(learner: :marcus, starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 10:00"))
      sunday = options_for(:chloe_today, from: Date.new(2026, 12, 13))[:days].first
      assert_equal "No free times on Sun 13 Dec.", sunday[:no_free_line]
      assert_equal({ date: "2026-12-14", button: "Next free day: Mon 14 Dec" }, sunday[:next_free])
    end

    test "the next free day can be after the page" do
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2026, 12, 28), ends_on: Date.new(2026, 12, 30))
      days = options_for(:chloe_today, from: Date.new(2026, 12, 24))[:days]
      assert_equal [ "No free times on Thu 24 Dec.", { date: "2026-12-31", button: "Next free day: Thu 31 Dec" } ],
                   days.first.values_at(:no_free_line, :next_free)
      assert_nil days.find { _1[:date] == "2026-12-25" }[:no_free_line]   # Friday, a day off
    end

    test "a holiday is said as a holiday, on a day with hours and on a day off" do
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 18))
      days = options_for(:chloe_today, from: Date.new(2026, 12, 13))[:days].index_by { _1[:date] }
      assert_equal [ [ false, true ], [ true, true ], [ false, false ] ],
                   days.values_at("2026-12-17", "2026-12-18", "2026-12-16").map { _1.values_at(:day_off, :holiday) }
    end

    test "during a period the series stays on the period's day and time (Task 8 note)" do
      SeriesPeriod.create!(recurring_series: recurring_series(:chloe_saturdays), from_on: Date.new(2026, 12, 12), until_on: Date.new(2027, 1, 2), offset_minutes: 22 * 60)
      assert_equal "The weekly lesson stays on Sundays at 9:00 am.", options_for(:chloe_today)[:scope_line]
    end

    test "only one lesson can be rescheduled here for now" do
      assert_equal "invalid_scope", refusal(:chloe_today, scope: "until").code
    end

    test "a lesson that has started or isn't confirmed is not reschedulable" do
      assert_equal "not_reschedulable", refusal(:marcus_today, at: t("2026-12-12 09:00")).code
      cancelled = refusal(:james_wong_cancelled)
      assert_equal [ "not_reschedulable", "This lesson is already cancelled." ], [ cancelled.code, cancelled.message ]
      assert_equal "not_reschedulable", refusal(:james_wu_request).code
    end

    test "the picker reads the diary once, however many lessons and series it has" do
      base = picker_queries(from: Date.new(2026, 12, 13))
      (14..18).each { create_confirmed(learner: :marcus, starts_at: t("2026-12-#{_1} 17:00"), ends_at: t("2026-12-#{_1} 18:00")) }
      recurring_series(:sarah_koh_wednesdays).update!(status: "active", lessons_created_until: Date.new(2026, 12, 12))
      assert_equal base, picker_queries(from: Date.new(2026, 12, 13))
      # One of them reads the group classes that hold their time, one the weekly classes, one the
      # coach's own hours on single dates, and one whether weather stopped the lesson being moved.
      assert_operator base, :<=, 24
    end

    test "searching for the next free date costs no query per day" do
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2026, 12, 28), ends_on: Date.new(2027, 1, 12))
      assert_equal picker_queries(from: Date.new(2026, 12, 13)), picker_queries(from: Date.new(2026, 12, 24))
    end

    private

    # The queries one picker answer makes, with the lesson and the coach read beforehand and no
    # query cache.
    def picker_queries(from:)
      coach_profile = CoachProfile.find(coach.id)
      lesson = Lesson.find(lessons(:chloe_today).id)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveRecord::Base.uncached do
        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
          RescheduleOptions.new(coach_profile, lesson, from: from, now: now).call
        end
      end
      count
    end
  end
end
