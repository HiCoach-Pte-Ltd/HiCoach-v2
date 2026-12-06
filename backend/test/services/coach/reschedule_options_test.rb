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
      assert_equal [ "this_lesson", "The series stays on Saturdays at 11:00 am.", nil ], result.values_at(:scope, :scope_line, :next_free_date)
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

    test "up to 27 days ahead; later, or before today, is invalid_date" do
      assert_equal "2027-01-08", options_for(:chloe_today, from: Date.new(2027, 1, 8))[:days].first[:date]
      assert_equal "invalid_date", refusal(:chloe_today, from: Date.new(2027, 1, 9)).code
      assert_equal "invalid_date", refusal(:chloe_today, from: Date.new(2026, 12, 11)).code
      assert_equal "Pick a date from today to 4 weeks ahead.", refusal(:chloe_today, from: Date.new(2027, 1, 9)).message
    end

    test "only one lesson can be rescheduled here for now" do
      assert_equal "invalid_scope", refusal(:chloe_today, scope: "until").code
    end

    test "a lesson that has started or isn't confirmed is not reschedulable" do
      assert_equal "not_reschedulable", refusal(:marcus_today, at: t("2026-12-12 09:00")).code
      assert_equal "not_reschedulable", refusal(:james_wong_cancelled).code
      assert_equal "not_reschedulable", refusal(:james_wu_request).code
    end

    test "the picker reads the diary once, however many lessons and series it has" do
      base = picker_queries(from: Date.new(2026, 12, 13))
      (14..18).each { create_confirmed(learner: :marcus, starts_at: t("2026-12-#{_1} 17:00"), ends_at: t("2026-12-#{_1} 18:00")) }
      recurring_series(:sarah_koh_wednesdays).update!(status: "active", lessons_created_until: Date.new(2026, 12, 12))
      assert_equal base, picker_queries(from: Date.new(2026, 12, 13))
      assert_operator base, :<=, 20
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
