require "test_helper"

module Coach
  class WeatherOptionsTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026, 9:25 am. Marcus: 9:00 to 10:00 am, S$80 on his card, today.
    def now = t("2026-12-12 09:25")
    def coach = coach_profiles(:daniel)

    def weather_options(fixture, now: self.now)
      lesson = fixture.is_a?(Symbol) ? lessons(fixture) : fixture
      WeatherOptions.new(coach, lesson, now: now).call
    end

    test "every 5 minutes from the start to now, each with what it means" do
      o = weather_options(:marcus_today)
      assert_equal %w[9:00\ am 9:05\ am 9:10\ am 9:15\ am 9:20\ am 9:25\ am], o[:stop_times].map { _1[:label] }
      assert_equal "Time played rounds up to the next 15 minutes.", o[:step_line]
      assert_nil o[:before_start]
      assert_equal LessonCard.call(lessons(:marcus_today)), o[:lesson]
      assert_equal({ stopped_at: "2026-12-12T09:00:00+08:00", label: "9:00 am", played_minutes: 0, unplayed_minutes: 60,
                     button: "Weather stop at 9:00 am",
                     lines: [ "Nothing played. Marcus gets 1 h of credit for booked or new lessons with you.", "Marcus's card is charged in full.",
                              "Your earnings for this lesson don't change.",
                              "Earnings counts the 1 h as lost to weather, because you teach it again for no new pay." ] }, o[:stop_times].first)
      assert_equal [ "30 min played. Marcus gets 30 min of credit for booked or new lessons with you.", "Marcus's card is charged in full.",
                     "Your earnings for this lesson don't change.",
                     "Earnings counts the 30 min as lost to weather, because you teach it again for no new pay." ], o[:stop_times].find { _1[:label] == "9:20 am" }[:lines]
      assert_equal [ 0, 15, 15, 15, 30, 30 ], o[:stop_times].map { _1[:played_minutes] }
    end

    test "with the whole-lesson choice every time is offered and nothing comes back" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 09:00"), ends_at: t("2026-12-12 10:00"),
                           weather_step_minutes: WeatherReport::WHOLE_LESSON)
      o = weather_options(l)
      assert_equal "You count the whole lesson as played when weather stops it.", o[:step_line]
      assert_equal 6, o[:stop_times].size
      assert_equal "Your earnings for this lesson don't change.", o[:stop_times].first[:lines].last
      assert_equal [ 60, 0, "The whole lesson counts as played, so no credit comes back." ],
                   o[:stop_times].first.values_at(:played_minutes, :unplayed_minutes).push(o[:stop_times].first[:lines].first)
    end

    test "a stop time that would give nothing back is not offered" do
      assert_equal "9:45 am", weather_options(:marcus_today, now: t("2026-12-12 09:59"))[:stop_times].last[:label]
    end

    test "a lesson paid with credits says its credit is used" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 09:00"), ends_at: t("2026-12-12 10:00"), reserved_credit_minutes: 60)
      assert_equal "The lesson's credit is used.", weather_options(l)[:stop_times].last[:lines][1]
    end

    test "part credit and part card says both" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 09:00"), ends_at: t("2026-12-12 10:30"), reserved_credit_minutes: 60)
      assert_equal "The lesson's credit is used and Marcus's card is charged in full.", weather_options(l)[:stop_times].last[:lines][1]
    end

    test "within 2 hours of the start there are no stop times, and a way to cancel for weather" do
      o = weather_options(:priya_next_sunday, now: t("2026-12-13 06:00"))
      assert_equal [ [], "Cancel for weather", "The lesson hasn't started. If weather stops it before then, cancel it for weather." ],
                   [ o[:stop_times], o.dig(:before_start, :button), o.dig(:before_start, :line) ]
    end

    test "more than 2 hours before the start, weather can't cancel the lesson yet: a line and no button" do
      o = weather_options(:priya_next_sunday, now: now)
      assert_equal [ [], nil, "The lesson hasn't started. You can cancel it for weather from 2 hours before it starts." ],
                   [ o[:stop_times], o.dig(:before_start, :button), o.dig(:before_start, :line) ]
      assert o[:before_start].key?(:button)
    end

    test "a free lesson: no credit comes back and nobody is charged" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 09:00"), ends_at: t("2026-12-12 10:00"), rate_cents: 0)
      assert_equal [ "30 min played. The lesson is free, so no credit comes back.", "Marcus isn't charged.",
                     "Your earnings for this lesson don't change." ], weather_options(l)[:stop_times].last[:lines]
      l.update!(surcharge_cents: 1500)
      assert_no_match(/lost to weather/, weather_options(l)[:stop_times].last[:lines].join(" "), "with a distance charge")
    end

    test "a lesson that cannot be reported is refused" do
      assert_equal "not_reportable", assert_raises(::Requests::Refused) { weather_options(:marcus_today, now: t("2026-12-12 10:00")) }.code
      assert_equal "not_reportable", assert_raises(::Requests::Refused) { weather_options(:james_wong_cancelled) }.code
    end

    test "after a report there are no options" do
      Weather::Report.new(coach, lessons(:marcus_today), stopped_at: t("2026-12-12 09:20"), now: now).call
      assert_equal "not_reportable", assert_raises(::Requests::Refused) { weather_options(:marcus_today) }.code
    end
  end
end
