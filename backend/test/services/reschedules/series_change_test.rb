require "test_helper"

module Reschedules
  # Changing a series for a period ("From this lesson until…") or for good ("This and all future lessons").
  class SeriesChangeTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def chloe = recurring_series(:chloe_saturdays)

    def propose_change(fixture, starts_at:, scope:, until_on: nil, weeks: [], at: now)
      Propose.new(coach, lessons(fixture), starts_at: starts_at, scope: scope, until_on: until_on, weeks: weeks, now: at).call
    end

    def accept_change(fixture, **options)
      request = propose_change(fixture, **options)
      Answer.new(request, by: lessons(fixture).payer, accept: true, now: now).call
      request.reload
    end

    def refusal(fixture, **options)
      assert_raises(Requests::Refused) { propose_change(fixture, **options) }
    end

    def starts(*fixtures) = fixtures.map { lessons(_1).reload.starts_at }

    # Chloe's Saturdays 11:00 am moved to Sundays 9:00 am (+22 h)
    test "from Sat 12 Dec until Sat 2 Jan: the lessons move and the series goes back to Saturdays after" do
      accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2))
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-20 09:00"), t("2027-01-03 09:00") ], starts(:chloe_today, :chloe_dec_19, :chloe_jan_2)
      next_one = Series::Occurrences.new(chloe.reload).between(t("2027-01-04 00:00"), t("2027-01-11 00:00")).first
      assert_equal t("2027-01-09 11:00"), next_one.starts_at
      period = SeriesPeriod.sole
      assert_equal [ Date.new(2026, 12, 12), Date.new(2027, 1, 2), 22 * 60 ], [ period.from_on, period.until_on, period.offset_minutes ]
      assert_equal "accepted", period.reschedule_request.status
    end

    test "the series holds the new time during the period and frees its usual time (decided 6 Dec)" do
      accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 2, 27))
      assert_equal chloe, Series::Holds.holder(coach, t("2027-02-14 09:00"), t("2027-02-14 10:00"))
      assert_nil Series::Holds.holder(coach, t("2027-02-13 11:00"), t("2027-02-13 12:00"))
      assert_equal chloe, Series::Holds.holder(coach, t("2027-03-06 11:00"), t("2027-03-06 12:00"))
    end

    test "all later is a period with no end" do
      accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      assert_nil SeriesPeriod.sole.until_on
      assert_equal chloe, Series::Holds.holder(coach, t("2027-06-13 09:00"), t("2027-06-13 10:00"))
      assert_equal t("2027-01-03 09:00"), lessons(:chloe_jan_2).reload.starts_at
    end

    # Nothing else in Daniel's diary after Sun 13 Dec: no other lessons, series, busy time, and the holiday earlier.
    def sparse_diary
      Lesson.where(coach_profile: coach).where.not(recurring_series: chloe).where("starts_at > ?", t("2026-12-13 12:00")).update_all(status: "cancelled")
      RecurringSeries.where(coach_profile: coach).where.not(id: chloe.id).update_all(status: "cancelled")
      CalendarBusyBlock.delete_all
      coach_holidays(:daniel_christmas).update!(starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 15))
    end

    test "all later with a sparse diary still moves every created lesson (review 1)" do
      sparse_diary
      accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-20 09:00"), t("2027-01-03 09:00") ], starts(:chloe_today, :chloe_dec_19, :chloe_jan_2)
    end

    # Marcus Tan, every Sunday 9:00 am from Sun 7 Feb.
    def marcus_sundays(status: "active", **attributes)
      RecurringSeries.create!({ coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: learners(:marcus).user,
                                weekday: 7, start_minute: 9 * 60, duration_minutes: 60, starts_on: Date.new(2027, 2, 7),
                                location_name: "Condo court, Tampines", status: status, rate_cents: 8000 }.merge(attributes))
    end

    test "accepting is refused when another series came to hold a later week's new time (review 2)" do
      req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      marcus_sundays
      e = assert_raises(Requests::Refused) { Answer.new(req, by: users(:lisa), accept: true, now: now).call }
      assert_equal "held_by_series", e.code
      assert_match "Marcus Tan's weekly lesson on Sundays holds this time.", e.message
      assert_equal [ "waiting", 0, t("2026-12-12 11:00") ], [ req.reload.status, SeriesPeriod.count, lessons(:chloe_today).reload.starts_at ]
    end

    test "accepting a series request declines a waiting series change that would meet it in a later week (review 2)" do
      req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      Requests::AcceptSeries.new(coach, marcus_sundays(status: "waiting_for_coach", created_at: now), now: now).call
      assert_equal "declined", req.reload.status
      assert Notification.exists?(user: users(:lisa), kind: "reschedule_withdrawn")
    end

    test "a series change for a period that ends before the series request's weeks is left waiting" do
      req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 30))
      Requests::AcceptSeries.new(coach, marcus_sundays(status: "waiting_for_coach", created_at: now), now: now).call
      assert_equal "waiting", req.reload.status
    end

    test "accepting a one-off booking at a later week's new time leaves a waiting series change: first time only" do
      req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      Requests::AcceptBooking.new(coach, create_request(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00")), now: now).call
      assert_equal "waiting", req.reload.status
    end

    test "lessons Extend creates later land at the new time" do
      accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      made = Series::Extend.new(chloe.reload, now: t("2026-12-20 03:17")).call
      assert_equal [ t("2027-01-10 09:00") ], made.map(&:starts_at)
      assert_equal t("2027-01-09 11:00"), made.first.series_usual_starts_at
    end

    test "a period ending before the created weeks end leaves the later lessons where they are" do
      accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2026, 12, 19))
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-20 09:00"), t("2027-01-02 11:00") ], starts(:chloe_today, :chloe_dec_19, :chloe_jan_2)
      assert_equal 0, lessons(:chloe_jan_2).times_rescheduled
    end

    test "a taken week left as skip is skipped; one given another time moves on its own" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2),
                    weeks: [ { date: "2026-12-19", choice: "move", starts_at: t("2026-12-19 17:00") } ])
      assert_equal t("2026-12-19 17:00"), lessons(:chloe_dec_19).reload.starts_at
      assert SeriesWeek.exists?(recurring_series: chloe, usual_starts_at: t("2026-12-19 11:00"), status: "moved", starts_at: t("2026-12-19 17:00"))
    end

    test "a taken week with no choice sent is skipped: not charged, the student told, named in the request" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      request = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2))
      assert_equal [ [ t("2026-12-19 11:00"), "skip" ] ], request.reschedule_request_weeks.map { [ _1.usual_starts_at, _1.choice ] }
      Answer.new(request, by: users(:lisa), accept: true, now: now).call
      l = lessons(:chloe_dec_19).reload
      assert_equal [ "cancelled", "week_skipped", t("2026-12-19 11:00") ], [ l.status, l.cancellation.reason, l.starts_at ]
      assert SeriesWeek.exists?(recurring_series: chloe, usual_starts_at: t("2026-12-19 11:00"), status: "skipped", reason: "taken")
      assert Notification.exists?(user: users(:lisa), kind: "week_skipped", lesson: l)
      assert_equal [ "2026-12-19" ], Notification.find_by!(kind: "reschedule_accepted").data["skipped_dates"]
    end

    test "a move outside that week is refused (decided 6 Dec)" do
      e = assert_raises(Requests::Refused) do
        propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2),
                                     weeks: [ { date: "2026-12-19", choice: "move", starts_at: t("2026-12-21 19:00") } ])
      end
      assert_equal "slot_not_offered", e.code
      assert_equal 0, RescheduleRequest.where(requested_by: users(:daniel)).count
    end

    test "a move to a taken time, or off the hour outside the suggestions, is refused" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      move = ->(at) { [ { date: "2026-12-19", choice: "move", starts_at: at } ] }
      change = ->(at) { refusal(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2), weeks: move.(at)).code }
      assert_equal "slot_not_offered", change.(t("2026-12-20 09:00"))   # Marcus Tan's lesson
      assert_equal "slot_not_offered", change.(t("2026-12-20 07:30"))   # neither a slot nor a suggestion
      assert_equal "slot_not_offered", change.(nil)
    end

    test "week choices must name weeks the change covers" do
      assert_equal "invalid_date", refusal(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2026, 12, 19),
                                                         weeks: [ { date: "2027-01-02", choice: "skip" } ]).code
      assert_equal "invalid_date", refusal(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2),
                                                         weeks: [ { date: "2026-12-20", choice: "skip" } ]).code
      assert_equal "invalid_date", refusal(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2),
                                                         weeks: [ { date: "2026-12-26", choice: "skip" } ]).code   # already skipped
      assert_equal "invalid_date", refusal(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2),
                                                         weeks: [ { date: "2026-12-19", choice: "maybe" } ]).code
    end

    test "a week taken after sending is skipped on acceptance (decided 6 Dec)" do
      req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2))
      create_confirmed(learner: :marcus, starts_at: t("2027-01-03 09:00"), ends_at: t("2027-01-03 10:00"))
      Answer.new(req, by: users(:lisa), accept: true, now: now).call
      assert_equal "cancelled", lessons(:chloe_jan_2).reload.status
      assert_equal [ "2027-01-02" ], Notification.where(kind: "reschedule_accepted").last.data["skipped_dates"]
      assert_equal [ "2027-01-02" ], Coach::LessonDetails.new(coach, lessons(:chloe_today).reload, now: now).call.dig(:reschedule, :skipped_dates)
    end

    test "a week taken after sending, beyond the created weeks, is skipped and never created" do
      req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      create_confirmed(learner: :marcus, starts_at: t("2027-02-07 09:00"), ends_at: t("2027-02-07 10:00"))
      Answer.new(req, by: users(:lisa), accept: true, now: now).call
      assert SeriesWeek.exists?(recurring_series: chloe, usual_starts_at: t("2027-02-06 11:00"), status: "skipped", reason: "taken")
      Series::Extend.new(chloe.reload, now: t("2027-01-20 03:17")).call
      refute chloe.lessons.exists?(series_usual_starts_at: t("2027-02-06 11:00"))
      assert_equal [ "2027-02-06" ], Notification.find_by!(kind: "reschedule_accepted").data["skipped_dates"]
    end

    test "a week skipped since sending is left alone on acceptance (Task 4c)" do
      req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2))
      Series::SkipWeek.call(chloe, usual_starts_at: t("2027-01-02 11:00"), reason: "coach", now: now)
      Answer.new(req, by: users(:lisa), accept: true, now: now).call
      l = lessons(:chloe_jan_2).reload
      assert_equal [ "cancelled", t("2027-01-02 11:00"), 0 ], [ l.status, l.starts_at, l.times_rescheduled ]
      assert_equal "coach", SeriesWeek.find_by!(recurring_series: chloe, usual_starts_at: t("2027-01-02 11:00")).reason
      assert_equal 1, chloe.lessons.where(series_usual_starts_at: t("2027-01-02 11:00")).count
      assert_equal [], Notification.find_by!(kind: "reschedule_accepted").data["skipped_dates"]
    end

    test "the holiday's skipped week stays skipped, and a new time in a holiday makes the week skipped" do
      accept_change(:chloe_today, starts_at: t("2026-12-17 17:00"), scope: "until", until_on: Date.new(2027, 1, 2))   # Thursdays 5:00 pm
      assert_equal "holiday", SeriesWeek.find_by!(recurring_series: chloe, usual_starts_at: t("2026-12-26 11:00")).reason
      assert_equal [ "cancelled", "week_skipped" ], [ lessons(:chloe_dec_19).reload.status, lessons(:chloe_dec_19).cancellation.reason ]   # Thu 24 Dec, the holiday
      assert_equal [ t("2026-12-17 17:00"), t("2027-01-07 17:00") ], starts(:chloe_today, :chloe_jan_2)
      assert_equal [ "2026-12-19" ], Notification.find_by!(kind: "reschedule_accepted").data["skipped_dates"]
    end

    test "a negative offset crossing midnight: Saturdays 11:00 am to the Thursday before, 5:00 pm" do
      accept_change(:chloe_dec_19, starts_at: t("2026-12-17 17:00"), scope: "all_later")
      assert_equal [ t("2026-12-12 11:00"), t("2026-12-17 17:00"), t("2026-12-31 17:00") ], starts(:chloe_today, :chloe_dec_19, :chloe_jan_2)
      assert_equal -(42 * 60), SeriesPeriod.sole.offset_minutes
      assert_equal chloe, Series::Holds.holder(coach, t("2027-01-07 17:00"), t("2027-01-07 18:00"))
      assert_nil Series::Holds.holder(coach, t("2027-01-09 11:00"), t("2027-01-09 12:00"))
    end

    test "stacked periods: lessons move to their week's new time, never by the offset" do
      # Ravi Nair's Mondays 7:00 pm, for good to Tuesdays from Mon 21 Dec, then for good to Wednesdays from Mon 28 Dec.
      accept_change(:ravi_nair_dec_21, starts_at: t("2026-12-22 19:00"), scope: "all_later")
      assert_equal [ t("2026-12-14 19:00"), t("2026-12-22 19:00"), t("2026-12-29 19:00") ], starts(:ravi_nair_dec_14, :ravi_nair_dec_21, :ravi_nair_dec_28)
      travel 1.second   # the later period is the one made later
      second = accept_change(:ravi_nair_dec_28, starts_at: t("2026-12-30 19:00"), scope: "all_later")
      assert_equal [ t("2026-12-22 19:00"), t("2026-12-30 19:00") ], starts(:ravi_nair_dec_21, :ravi_nair_dec_28)
      assert_equal 48 * 60, SeriesPeriod.find_by!(reschedule_request: second).offset_minutes
      series = recurring_series(:ravi_mondays).reload
      assert_equal t("2027-01-06 19:00"), Series::Occurrences.new(series).between(t("2027-01-04 00:00"), t("2027-01-11 00:00")).first.starts_at
      assert_equal series, Series::Holds.holder(coach, t("2027-01-06 19:00"), t("2027-01-06 20:00"))
      assert_nil Series::Holds.holder(coach, t("2027-01-05 19:00"), t("2027-01-05 20:00"))
    end

    test "a lesson moved on its own earlier follows the change; another week moved on its own stays" do
      first = RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:lisa), scope: "this_lesson",
                                        new_starts_at: t("2026-12-12 16:00"), new_ends_at: t("2026-12-12 17:00"), created_at: now)
      Answer.new(first, by: users(:daniel), accept: true, now: now).call
      second = RescheduleRequest.create!(lesson: lessons(:chloe_jan_2), requested_by: users(:lisa), scope: "this_lesson",
                                         new_starts_at: t("2027-01-02 16:00"), new_ends_at: t("2027-01-02 17:00"), created_at: now)
      Answer.new(second, by: users(:daniel), accept: true, now: now).call
      accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-20 09:00"), t("2027-01-02 16:00") ], starts(:chloe_today, :chloe_dec_19, :chloe_jan_2)
      assert_nil SeriesWeek.find_by(recurring_series: chloe, usual_starts_at: t("2026-12-12 11:00"))
      assert_equal t("2026-12-13 09:00"), Series::Occurrences.new(chloe.reload).for_usual(t("2026-12-12 11:00")).starts_at
    end

    test "accepting declines requests waiting for the new times, not for the usual ones" do
      at_new = create_request(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      far = create_request(learner: :priya, starts_at: t("2027-02-14 09:30"), ends_at: t("2027-02-14 10:30"))
      at_usual = create_request(learner: :alex, starts_at: t("2027-01-09 11:00"), ends_at: t("2027-01-09 12:00"))
      accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      assert_equal [ "declined", "declined", "waiting_for_coach" ], [ at_new, far, at_usual ].map { _1.reload.status }
      assert Notification.exists?(user: users(:marcus), kind: "time_taken")
    end

    test "declining leaves every lesson where it is" do
      req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      Answer.new(req, by: users(:lisa), accept: false, now: now).call
      assert_equal [ t("2026-12-12 11:00"), t("2026-12-19 11:00") ], starts(:chloe_today, :chloe_dec_19)
      assert_equal [ "declined", 0 ], [ req.reload.status, SeriesPeriod.count ]
    end

    test "sending tells Lisa with the scope, and a time the picker doesn't offer is refused" do
      propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2))
      n = Notification.find_by!(user: users(:lisa), kind: "reschedule_proposed")
      assert_equal [ "until", "2027-01-02" ], n.data.values_at("scope", "until_on")
      RescheduleRequest.delete_all
      assert_equal "slot_not_offered", refusal(:chloe_today, starts_at: t("2026-12-13 08:00"), scope: "all_later").code   # Priya Lim
      assert_equal "slot_not_offered", refusal(:chloe_today, starts_at: t("2026-12-19 11:00"), scope: "all_later").code   # a week on
      assert_equal "invalid_date", refusal(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 3)).code
      assert_equal "invalid_scope", refusal(:priya_next_sunday, starts_at: t("2026-12-13 09:00"), scope: "all_later").code
    end

    test "a time another series holds in a later week is refused" do
      lessons(:ravi_nair_dec_14).update!(status: "cancelled")
      assert_equal "slot_not_offered", refusal(:chloe_today, starts_at: t("2026-12-14 19:00"), scope: "all_later").code
    end

    test "another series change on the series can't be sent while one waits" do
      propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      e = refusal(:chloe_dec_19, starts_at: t("2026-12-20 10:00"), scope: "all_later")
      assert_equal [ "reschedule_waiting", "A change to Chloe's weekly lesson is already waiting for an answer." ], [ e.code, e.message ]
    end

    test "one lesson the waiting change covers can't be moved on its own; one it doesn't cover can (review 7)" do
      propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2026, 12, 19))
      e = refusal(:chloe_dec_19, starts_at: t("2026-12-20 10:00"), scope: "this_lesson")
      assert_equal [ "reschedule_waiting", "A change to Chloe's weekly lesson is already waiting for an answer." ], [ e.code, e.message ]
      e = assert_raises(Requests::Refused) { Coach::RescheduleOptions.new(coach, lessons(:chloe_dec_19), now: now).call }
      assert_equal "reschedule_waiting", e.code
      assert propose_change(:chloe_jan_2, starts_at: t("2027-01-03 10:00"), scope: "this_lesson")
    end

    test "sending many weeks' other times reads the diary once (review 9)" do
      move = ->(date, at) { { date: date, choice: "move", starts_at: at } }
      one = propose_queries(weeks: [ move.("2026-12-19", t("2026-12-19 17:00")) ])
      three = propose_queries(weeks: [ move.("2026-12-19", t("2026-12-19 17:00")), move.("2027-01-02", t("2027-01-02 17:00")),
                                       move.("2027-01-09", t("2027-01-09 17:00")) ])
      assert_equal one + 2 * 2, three   # each more week: only its row's uniqueness check and insert
    end

    def propose_queries(weeks:)
      RescheduleRequest.where(requested_by: users(:daniel)).destroy_all
      Notification.delete_all
      fresh_coach = CoachProfile.find(coach.id)
      lesson = Lesson.find(lessons(:chloe_today).id)
      count = 0
      counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
      # Without the query cache: which reads it answers depends on the order the rows happen to come in.
      ActiveRecord::Base.uncached do
        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
          Propose.new(fresh_coach, lesson, starts_at: t("2026-12-13 09:00"), scope: "all_later", weeks: weeks, now: now).call
        end
      end
      count
    end

    test "test_second_call_changes_nothing" do
      propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      assert_no_difference([ "RescheduleRequest.count", "RescheduleRequestWeek.count", "Notification.count" ]) do
        assert_equal "reschedule_waiting", refusal(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later").code
      end
    end

    test "a second answer changes nothing" do
      req = accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      assert_no_difference([ "SeriesPeriod.count", "Notification.count", "SeriesWeek.count" ]) do
        e = assert_raises(Requests::Refused) { Answer.new(req, by: users(:lisa), accept: true, now: now).call }
        assert_equal "not_waiting", e.code
      end
    end

    test "the coach answers a student's series change the same way" do
      req = RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:lisa), scope: "all_later",
                                      new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"), created_at: now)
      Answer.new(req, by: users(:daniel), accept: true, now: now).call
      assert_equal [ t("2026-12-12 11:00"), t("2026-12-20 09:00"), t("2027-01-03 09:00") ], starts(:chloe_today, :chloe_dec_19, :chloe_jan_2)
      assert Notification.exists?(user: users(:lisa), kind: "reschedule_accepted")
    end

    test "accepting is refused when a confirmed lesson took the first new time since sending" do
      req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
      create_confirmed(learner: :marcus, starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 10:00"))
      assert_equal "time_taken", assert_raises(Requests::Refused) { Answer.new(req, by: users(:lisa), accept: true, now: now).call }.code
      assert_equal 0, SeriesPeriod.count
    end

    def end_series_from(fixture)
      Lessons::CancelByCoach.new(coach, lessons(fixture), reason: "other", scope: "all_later", note: "Court closed", now: now).call
    end

    test "a series change can't be proposed once the series has ended; this lesson only still can" do
      end_series_from(:chloe_jan_2)
      assert_equal "invalid_scope", refusal(:chloe_dec_19, starts_at: t("2026-12-20 09:00"), scope: "all_later").code
      assert_equal "invalid_scope", refusal(:chloe_dec_19, starts_at: t("2026-12-20 09:00"), scope: "until", until_on: Date.new(2026, 12, 26)).code
      assert_equal "waiting", propose_change(:chloe_dec_19, starts_at: t("2026-12-19 08:00"), scope: "this_lesson").status
    end

    test "a series change answered after the series ended lapses and is refused" do
      request = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2026, 12, 19))
      end_series_from(:chloe_jan_2)
      assert_equal "waiting", request.reload.status   # its weeks end before Sat 2 Jan
      e = assert_raises(Requests::Refused) { Answer.new(request, by: users(:lisa), accept: true, now: now).call }
      assert_equal "not_waiting", e.code
      assert_equal "lapsed", request.reload.status
      assert_equal t("2026-12-12 11:00"), lessons(:chloe_today).reload.starts_at
      assert_empty SeriesPeriod.where(recurring_series: chloe)
      refute Notification.exists?(kind: %w[reschedule_accepted reschedule_declined])
    end

    test "declining a series change after the series ended lapses it too" do
      request = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2026, 12, 19))
      end_series_from(:chloe_jan_2)
      assert_equal "not_waiting", assert_raises(Requests::Refused) { Answer.new(request, by: users(:lisa), accept: false, now: now).call }.code
      assert_equal "lapsed", request.reload.status
    end
  end
end
