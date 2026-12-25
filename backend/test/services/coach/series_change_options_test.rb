require "test_helper"

module Coach
  class SeriesChangeOptionsTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def change_options(fixture, scope:, until_on: nil, from: "2026-12-13", at: now)
      SeriesChangeOptions.new(coach, lessons(fixture), scope: scope, until_on: until_on && Date.iso8601(until_on.to_s),
                                                       from: from && Date.iso8601(from), now: at).call
    end

    def slot(result, starts_at)
      result[:days].flat_map { _1[:slots] }.find { _1[:starts_at] == starts_at }
    end

    def week_options(fixture, date:, starts_at:, scope: "all_later", until_on: nil)
      TakenWeekOptions.new(coach, lessons(fixture), date: Date.iso8601(date), starts_at: Time.zone.iso8601(starts_at),
                                                    scope: scope, until_on: until_on, now: now).call
    end

    test "a week taken at the new time is listed, not refused" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      s = slot(change_options(:chloe_today, scope: "until", until_on: "2027-01-02"), "2026-12-13T09:00:00+08:00")
      assert_equal "free", s[:state]
      assert_equal [ { date: "2026-12-19", line: "Sun 20 Dec is taken" } ], s[:taken_weeks]   # keyed by the usual date, named by the new one
    end

    test "the period line and the all-later line" do
      until_result = change_options(:chloe_today, scope: "until", until_on: "2027-01-02")
      assert_equal [ "until", "From Sat 12 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am." ],
                   until_result.values_at(:scope, :scope_line)
      all_later = change_options(:chloe_today, scope: "all_later")
      assert_equal [ "all_later", "This and all future lessons." ], all_later.values_at(:scope, :scope_line)
      assert_equal "From Sun 13 Dec, every Sun at 9:00 am.", slot(all_later, "2026-12-13T09:00:00+08:00")[:scope_line]
      assert_nil slot(all_later, "2026-12-13T08:00:00+08:00")[:scope_line]   # Priya Lim's lesson
      assert_equal "Send Sun 13 Dec, 9:00 am to Lisa", slot(all_later, "2026-12-13T09:00:00+08:00")[:button]
    end

    test "a time held by another series is not offered for all later" do
      slots = change_options(:chloe_jan_2, scope: "all_later", from: "2027-01-04")[:days].first[:slots]
      assert_equal [ "series", "Ravi Nair's weekly lesson", nil ],
                   slots.find { _1[:starts_at] == "2027-01-04T19:00:00+08:00" }.values_at(:state, :line, :button)   # not created yet
    end

    test "another series holding the new time in a later week takes the slot; its lessons only take weeks" do
      lessons(:ravi_nair_dec_14).update!(status: "cancelled")
      held = slot(change_options(:chloe_today, scope: "until", until_on: "2027-01-02", from: "2026-12-14"), "2026-12-14T19:00:00+08:00")
      assert_equal [ "series", "Ravi Nair" ], held.values_at(:state, :learner_name)
      free = slot(change_options(:chloe_today, scope: "until", until_on: "2026-12-26", from: "2026-12-14"), "2026-12-14T19:00:00+08:00")
      assert_equal [ "free", [ { date: "2026-12-19", line: "Mon 21 Dec is taken" } ] ], free.values_at(:state, :taken_weeks)
    end

    test "a time a week or more from this week's usual time can't be sent: a period moves each week by less than a week" do
      refute SeriesChangeOptions.offered?(coach, lessons(:chloe_today), t("2026-12-19 09:00"), scope: "all_later", until_on: nil, now: now)
      assert SeriesChangeOptions.offered?(coach, lessons(:chloe_today), t("2026-12-17 20:00"), scope: "all_later", until_on: nil, now: now)
    end

    test "the lesson's own time is current; its own series' lessons and holds don't take the new time" do
      result = change_options(:chloe_today, scope: "all_later", from: "2026-12-12")
      assert_equal "current", slot(result, "2026-12-12T11:00:00+08:00")[:state]
      assert_equal "free", slot(result, "2026-12-12T10:00:00+08:00")[:state]
      assert_equal [], slot(result, "2026-12-12T10:00:00+08:00")[:taken_weeks]
    end

    test "the series' own lessons that move with the change don't take a slot; one that stays does (review 5)" do
      # An earlier change put Sat 19 Dec's lesson on Mon 14 Dec, 7:00 am.
      SeriesPeriod.create!(recurring_series: recurring_series(:chloe_saturdays), from_on: Date.new(2026, 12, 19), offset_minutes: -(5 * 24 + 4) * 60)
      lessons(:chloe_dec_19).move_to!(t("2026-12-14 07:00"), t("2026-12-14 08:00"))
      assert_equal "free", slot(change_options(:chloe_today, scope: "all_later", from: "2026-12-14"), "2026-12-14T07:00:00+08:00")[:state]
      assert_equal "free", slot(change_options(:chloe_today, scope: "until", until_on: "2026-12-19", from: "2026-12-14"), "2026-12-14T07:00:00+08:00")[:state]
      SeriesWeek.create!(recurring_series: recurring_series(:chloe_saturdays), usual_starts_at: t("2026-12-19 11:00"), status: "moved",
                         reason: "coach_choice", starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:00"), lesson: lessons(:chloe_dec_19))
      lessons(:chloe_today).reload
      assert_equal [ "lesson", "Chloe" ], slot(change_options(:chloe_today, scope: "all_later", from: "2026-12-14"), "2026-12-14T07:00:00+08:00").values_at(:state, :learner_name)
    end

    test "in week options, this lesson takes nothing either: it moves with the change" do
      SeriesWeek.create!(recurring_series: recurring_series(:chloe_saturdays), usual_starts_at: t("2026-12-12 11:00"), status: "moved",
                         reason: "coach_choice", starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:00"), lesson: lessons(:chloe_today))
      lessons(:chloe_today).move_to!(t("2026-12-14 07:00"), t("2026-12-14 08:00"))
      w = week_options(:chloe_today, date: "2026-12-19", starts_at: "2026-12-13T09:00:00+08:00")
      assert_equal "free", w[:days].first[:slots].find { _1[:starts_at] == "2026-12-14T07:00:00+08:00" }[:state]
    end

    test "a series change waiting on another lesson of the series: the picker refuses, naming the series (review 6)" do
      Reschedules::Propose.new(coach, lessons(:chloe_today), starts_at: t("2026-12-13 09:00"), scope: "all_later", now: now).call
      e = assert_raises(::Requests::Refused) { change_options(:chloe_dec_19, scope: "all_later", from: nil) }
      assert_equal [ "reschedule_waiting", "A change to Chloe's weekly lesson is already waiting for an answer." ], [ e.code, e.message ]
      e = assert_raises(::Requests::Refused) { week_options(:chloe_dec_19, date: "2027-01-02", starts_at: "2026-12-20T09:00:00+08:00") }
      assert_equal "reschedule_waiting", e.code
    end

    test "the picker pages only over the days within 6 days of the week's usual date (review 8)" do
      assert_equal (12..18).map { "2026-12-#{_1}" }, change_options(:chloe_today, scope: "all_later", from: nil)[:days].map { _1[:date] }
      assert_equal (13..18).map { "2026-12-#{_1}" }, change_options(:chloe_today, scope: "all_later")[:days].map { _1[:date] }
      e = assert_raises(::Requests::Refused) { change_options(:chloe_today, scope: "all_later", from: "2026-12-19") }
      assert_equal [ "invalid_date", "Pick a date the picker shows." ], [ e.code, e.message ]
      assert_equal %w[2027-01-04 2027-01-05 2027-01-06 2027-01-07 2027-01-08],
                   change_options(:chloe_jan_2, scope: "all_later", from: "2027-01-04")[:days].map { _1[:date] }
      assert_equal "2026-12-27", change_options(:chloe_jan_2, scope: "all_later", from: "2026-12-27")[:days].first[:date]
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { change_options(:chloe_jan_2, scope: "all_later", from: "2026-12-26") }.code
    end

    test "the until date must be one of the series' next 26 dates; a one-off lesson has no series change" do
      e = assert_raises(::Requests::Refused) { change_options(:chloe_today, scope: "until", until_on: "2027-01-03") }
      assert_equal [ "invalid_date", "That date isn't one of the weekly lesson's weeks." ], [ e.code, e.message ]
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { change_options(:chloe_today, scope: "until") }.code
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { change_options(:chloe_today, scope: "until", until_on: "2026-12-12") }.code
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { change_options(:chloe_today, scope: "until", until_on: "2027-06-19") }.code
      assert change_options(:chloe_today, scope: "until", until_on: "2027-06-12")
      assert_equal "invalid_scope", assert_raises(::Requests::Refused) { change_options(:priya_next_sunday, scope: "until", until_on: "2026-12-20") }.code
      assert_equal "invalid_scope", assert_raises(::Requests::Refused) { change_options(:chloe_today, scope: "this_lesson") }.code
    end

    test "the picker for a series change reads the diary with a fixed number of queries, however many weeks" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      picker_queries(scope: "until", until_on: "2026-12-19") # reads the coach's own hours, once
      short = picker_queries(scope: "until", until_on: "2026-12-19")
      assert_equal short, picker_queries(scope: "until", until_on: "2027-06-12")
      all_later = picker_queries(scope: "all_later")   # four more: where the diary ends (the last group class too)
      CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2027, 8, 1), ends_on: Date.new(2027, 8, 2), set_at: now)
      create_confirmed(learner: :priya, starts_at: t("2027-03-07 09:00"), ends_at: t("2027-03-07 10:00"))
      assert_equal all_later, picker_queries(scope: "all_later")
      # With the group classes that hold a time, the weekly classes, and whether weather stopped the lesson.
      assert_operator all_later, :<=, 33
    end

    test "another time for a taken week: that day's nearest free times first, all inside its Monday-to-Sunday week" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      w = week_options(:chloe_today, date: "2026-12-19", starts_at: "2026-12-13T09:00:00+08:00")
      assert_equal [ "2026-12-19", "Another time for Sun 20 Dec", "Sun 20 Dec, 8:00 am" ], [ w[:date], w[:title], w[:suggestions].first[:label] ]
      assert w[:suggestions].all? { (Date.new(2026, 12, 14)..Date.new(2026, 12, 20)).cover?(Time.zone.iso8601(_1[:starts_at]).to_date) }
      assert_equal %w[2026-12-14 2026-12-20], [ w[:days].first[:date], w[:days].last[:date] ]
      sat = w[:days].find { _1[:date] == "2026-12-19" }[:slots]
      assert_equal "free", sat.find { _1[:starts_at] == "2026-12-19T11:00:00+08:00" }[:state]   # the week's own lesson moves away
    end

    test "week options refuse a date that isn't a later week of the series" do
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { week_options(:chloe_today, date: "2026-12-20", starts_at: "2026-12-13T09:00:00+08:00") }.code
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { week_options(:chloe_today, date: "2026-12-12", starts_at: "2026-12-13T09:00:00+08:00") }.code
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { week_options(:chloe_today, date: "2026-12-26", starts_at: "2026-12-13T09:00:00+08:00") }.code   # skipped
      assert_equal "slot_not_offered", assert_raises(::Requests::Refused) { week_options(:chloe_today, date: "2026-12-19", starts_at: "2026-12-19T11:00:00+08:00") }.code
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { week_options(:chloe_today, date: "2027-01-02", starts_at: "2026-12-13T09:00:00+08:00", scope: "until", until_on: Date.new(2026, 12, 19)) }.code
      assert_equal "invalid_scope", assert_raises(::Requests::Refused) { week_options(:chloe_today, date: "2026-12-19", starts_at: "2026-12-13T09:00:00+08:00", scope: "this_lesson") }.code
    end

    private

    def picker_queries(**options)
      lesson = lessons(:chloe_today).reload
      lesson.recurring_series
      coach.user
      count = 0
      counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
        SeriesChangeOptions.new(coach, lesson, scope: options[:scope], until_on: options[:until_on] && Date.iso8601(options[:until_on]),
                                               from: Date.new(2026, 12, 13), now: now).call
      end
      count
    end

    test "no series change is offered once the series has ended" do
      Lessons::CancelByCoach.new(coach, lessons(:chloe_jan_2), reason: "other", scope: "all_later", note: "Court closed", now: now).call
      assert_equal "invalid_scope", assert_raises(::Requests::Refused) { change_options(:chloe_dec_19, scope: "all_later", from: "2026-12-14") }.code
      assert_equal "invalid_scope", assert_raises(::Requests::Refused) {
        week_options(:chloe_dec_19, date: "2026-12-26", starts_at: "2026-12-20T09:00:00+08:00")
      }.code
    end
  end
end
