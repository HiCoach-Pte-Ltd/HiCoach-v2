require "test_helper"

module Series
  class ExtendTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def ravi = recurring_series(:ravi_mondays)

    test "creates every week starting before 00:00 on today + 28 days, with the series' snapshots" do
      made = Extend.new(ravi, now: now).call
      assert_equal [ t("2027-01-04 19:00") ], made.map(&:starts_at)   # 28 days on is Sat 9 Jan
      l = made.first
      assert_equal [ "confirmed", "series", ravi, t("2027-01-04 20:00") ], [ l.status, l.created_via, l.recurring_series, l.ends_at ]
      assert_equal [ 8000, 24, 0, "Condo court, Novena", learners(:ravi_nair), users(:ravi_nair), sports(:tennis) ],
                   [ l.rate_cents, l.cancellation_window_hours, l.reserved_credit_minutes, l.location_name, l.learner, l.payer, l.sport ]
      assert_equal Date.new(2027, 1, 8), ravi.reload.lessons_created_until
    end

    test "says the day the next week's lesson will be made, past a week that can't have one" do
      Extend.new(ravi, now: now).call # up to Mon 4 Jan
      far = Date.new(2027, 6, 1)
      assert_equal Date.new(2026, 12, 15), Extend.new(ravi, now: now).next_made_on(before: far)
      assert_nil Extend.new(ravi, now: now).next_made_on(before: Date.new(2027, 1, 10))
      assert_empty Extend.new(ravi, now: t("2026-12-14 03:17")).call
      assert_equal [ t("2027-01-11 19:00") ], Extend.new(ravi, now: t("2026-12-15 03:17")).call.map(&:starts_at)

      CoachHoliday.create!(coach_profile: ravi.coach_profile, starts_on: Date.new(2027, 1, 18), ends_on: Date.new(2027, 1, 18))
      assert_equal Date.new(2026, 12, 29), Extend.new(ravi, now: t("2026-12-15 04:00")).next_made_on(before: far), "Mon 18 Jan is a holiday"
    end

    test "test_extend_skips_holiday_weeks" do
      SeriesWeek.delete_all   # the fixture's holiday skips, so Extend has to make them
      made = Extend.new(recurring_series(:sarah_chen_thursdays), now: t("2026-12-20 03:17")).call
      refute made.any? { _1.starts_at.in_time_zone.to_date == Date.new(2026, 12, 24) }
      assert SeriesWeek.exists?(recurring_series: recurring_series(:sarah_chen_thursdays), usual_starts_at: t("2026-12-24 18:00"), status: "skipped", reason: "holiday")
      assert made.any? { _1.starts_at.in_time_zone.to_date == Date.new(2027, 1, 14) }   # the week after the holiday is still created
    end

    test "a holiday week is skipped with the holiday, and the payer is told it is skipped, once" do
      SeriesWeek.delete_all
      series = recurring_series(:sarah_chen_thursdays)
      Extend.new(series, now: t("2026-12-20 03:17")).call
      assert_equal coach_holidays(:daniel_christmas), SeriesWeek.find_by!(usual_starts_at: t("2026-12-24 18:00")).coach_holiday
      notes = Notification.where(kind: "week_skipped", recurring_series: series)
      assert_equal [ [ series.payer_id, "holiday", "2026-12-24" ] ], notes.map { [ _1.user_id, _1.data["reason"], _1.data["usual_date"] ] }
      assert_no_difference("Notification.count") { Extend.new(series, now: t("2026-12-20 03:17")).call }
    end

    test "a one-off confirmed before the series existed makes that week skipped, and the student is told" do
      one_off = create_confirmed(learner: :marcus, starts_at: t("2027-01-11 19:00"), ends_at: t("2027-01-11 20:00"))
      Extend.new(ravi, now: t("2026-12-15 03:17")).call
      assert SeriesWeek.exists?(usual_starts_at: t("2027-01-11 19:00"), status: "skipped", reason: "taken")
      n = Notification.find_by!(user: users(:ravi_nair), kind: "week_skipped")
      assert_equal [ "taken", "2027-01-11" ], n.data.values_at("reason", "usual_date")
      assert_equal "confirmed", one_off.reload.status
    end

    test "a group class takes the week once a student has joined it, not before" do
      classes = [ "2027-01-04", "2027-01-11" ].map do |day|
        GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("#{day} 18:30"),
                           ends_at: t("#{day} 20:00"), location_name: "Kallang Tennis Centre", capacity: 2,
                           rates: { "1" => 8000, "2" => 6000 })
      end
      GroupClassPlace.create!(group_class: classes.last, learner: learners(:marcus), payer: users(:marcus))
      made = Extend.new(ravi, now: t("2026-12-15 03:17")).call
      assert_equal [ t("2027-01-04 19:00") ], made.map(&:starts_at)
      assert SeriesWeek.exists?(usual_starts_at: t("2027-01-11 19:00"), status: "skipped", reason: "taken")
    end

    test "a lesson waiting for the student takes the week too; a request waiting for the coach does not" do
      create_confirmed(learner: :marcus, starts_at: t("2027-01-04 19:30"), ends_at: t("2027-01-04 20:30"), status: "waiting_for_student")
      create_confirmed(learner: :priya, starts_at: t("2027-01-11 19:00"), ends_at: t("2027-01-11 20:00"), status: "waiting_for_coach")
      made = Extend.new(ravi, now: t("2026-12-15 03:17")).call
      assert_equal [ t("2027-01-11 19:00") ], made.map(&:starts_at)
      assert SeriesWeek.exists?(usual_starts_at: t("2027-01-04 19:00"), reason: "taken")
    end

    test "a lesson that only touches the week does not take it" do
      create_confirmed(learner: :marcus, starts_at: t("2027-01-04 18:00"), ends_at: t("2027-01-04 19:00"))
      assert_equal [ t("2027-01-04 19:00") ], Extend.new(ravi, now: now).call.map(&:starts_at)
    end

    test "a student holiday skips the week: the student's own, or this coach's for the student" do
      StudentHoliday.create!(learner: learners(:ravi_nair), set_by: users(:ravi_nair), starts_on: Date.new(2027, 1, 4), ends_on: Date.new(2027, 1, 4))
      StudentHoliday.create!(learner: learners(:ravi_nair), set_by: users(:daniel), coach_profile: coach_profiles(:daniel),
                             starts_on: Date.new(2027, 1, 11), ends_on: Date.new(2027, 1, 11))
      assert_empty Extend.new(ravi, now: t("2026-12-15 03:17")).call
      assert_equal 2, SeriesWeek.where(recurring_series: ravi, status: "skipped", reason: "student_holiday").count
      assert_equal [ [ "student_holiday", "2027-01-04" ], [ "student_holiday", "2027-01-11" ] ],
                   Notification.where(kind: "week_skipped").map { _1.data.values_at("reason", "usual_date") }.sort
    end

    test "another coach's holiday for the student does not skip the week" do
      StudentHoliday.create!(learner: learners(:ravi_nair), set_by: users(:other_coach), coach_profile: coach_profiles(:mei),
                             starts_on: Date.new(2027, 1, 4), ends_on: Date.new(2027, 1, 4))
      assert_equal [ t("2027-01-04 19:00") ], Extend.new(ravi, now: now).call.map(&:starts_at)
    end

    test "a moved week not created yet is created at its own time" do
      week = SeriesWeek.create!(recurring_series: ravi, usual_starts_at: t("2027-01-04 19:00"), status: "moved",
                                starts_at: t("2027-01-05 07:00"), ends_at: t("2027-01-05 08:00"), reason: "coach_choice")
      made = Extend.new(ravi, now: now).call
      assert_equal [ t("2027-01-05 07:00") ], made.map(&:starts_at)
      assert_equal made.first, week.reload.lesson
    end

    test "a period's weeks are created at the shifted time, known by their usual start" do
      SeriesPeriod.create!(recurring_series: ravi, from_on: Date.new(2027, 1, 4), until_on: nil, offset_minutes: 24 * 60)
      made = Extend.new(ravi, now: now).call
      assert_equal [ [ t("2027-01-05 19:00"), t("2027-01-04 19:00") ] ], made.map { [ _1.starts_at, _1.series_usual_starts_at ] }
    end

    test "a cancelled lesson made during a period keeps its week when a newer period changes the time" do
      SeriesPeriod.create!(recurring_series: ravi, from_on: Date.new(2027, 1, 4), until_on: nil, offset_minutes: 24 * 60)
      Extend.new(ravi, now: now).call.sole.update!(status: "cancelled")
      SeriesPeriod.create!(recurring_series: ravi, from_on: Date.new(2027, 1, 4), until_on: nil, offset_minutes: 48 * 60)
      assert_empty Extend.new(ravi, now: t("2026-12-12 09:00")).call
      refute Lesson.exists?(recurring_series: ravi, starts_at: t("2027-01-06 19:00"))
    end

    test "a lesson moved onto a later week's usual time takes that week; it does not stand in for it" do
      lessons(:ravi_nair_dec_28).move_to!(t("2027-01-04 19:00"), t("2027-01-04 20:00"))
      assert_empty Extend.new(ravi, now: now).call
      assert SeriesWeek.exists?(recurring_series: ravi, usual_starts_at: t("2027-01-04 19:00"), status: "skipped", reason: "taken")
      assert_equal [ "confirmed", t("2026-12-28 19:00") ], [ lessons(:ravi_nair_dec_28).reload.status, lessons(:ravi_nair_dec_28).series_usual_starts_at ]
    end

    test "never a second lesson for a week whose lesson was moved or cancelled" do
      lessons(:ravi_nair_dec_21).move_to!(t("2026-12-22 19:00"), t("2026-12-22 20:00"))
      lessons(:ravi_nair_dec_28).update!(status: "cancelled")
      ravi.update!(lessons_created_until: Date.new(2026, 12, 13))
      assert_equal [ t("2027-01-04 19:00") ], Extend.new(ravi, now: now).call.map(&:starts_at)
    end

    test "weeks already started are not created" do
      ravi.update!(lessons_created_until: nil)
      Lesson.where(recurring_series: ravi).delete_all
      made = Extend.new(ravi, now: t("2026-12-14 19:30")).call
      assert_equal t("2026-12-21 19:00"), made.map(&:starts_at).min
    end

    test "extend is idempotent" do
      Extend.new(ravi, now: now).call
      assert_no_difference([ "Lesson.count", "SeriesWeek.count", "Notification.count" ]) { Extend.new(ravi, now: now).call }
    end

    test "a week made later keeps the weekly lesson's own cancellation time, the night before" do
      ravi.update!(cancellation_night_before_minute: 21 * 60)
      made = Extend.new(ravi, now: now).call.sole
      assert_equal [ t("2027-01-04 19:00"), t("2027-01-03 21:00") ], [ made.starts_at, made.cancellation_window_closes_at ]
    end

    test "a week made later still charges the distance when no trip happens, when the coach chose so at booking" do
      ravi.update!(surcharge_cents: 1000, surcharge_km: 5, surcharge_when_no_trip: true)
      made = Extend.new(ravi, now: now).call.sole
      made.update!(status: "cancelled")
      assert_equal Lesson.price_cents_for(made.rate_cents, made.duration_minutes) + 1000, Lessons::Payment.new(made, now: now).card_cents
    end

    test "a weekly lesson with a last day ends once its last lesson is over, not before" do
      ravi.update!(ends_on: Date.new(2026, 12, 28))   # its last lesson is Mon 28 Dec, 7:00 to 8:00 pm
      assert_empty Extend.new(ravi, now: t("2026-12-28 19:30")).call
      assert_equal "active", ravi.reload.status
      assert_empty Extend.new(ravi, now: t("2026-12-29 03:17")).call
      assert_equal "ended", ravi.reload.status
    end

    test "a series that is not active is not extended" do
      series = recurring_series(:sarah_koh_wednesdays)
      assert_empty Extend.new(series, now: now).call
      assert_nil series.reload.lessons_created_until
    end

    test "the daily extend still counts a lesson link as taking the week" do
      link = create_confirmed(learner: :marcus, starts_at: t("2027-01-11 19:00"), ends_at: t("2027-01-11 20:00"),
                              status: "waiting_for_student", created_via: "payment_link")
      Series::Extend.new(recurring_series(:ravi_mondays), now: t("2026-12-15 03:17")).call
      assert SeriesWeek.exists?(usual_starts_at: t("2027-01-11 19:00"), status: "skipped", reason: "taken")
      assert_equal "waiting_for_student", link.reload.status
    end

    test "while a series is being accepted, a lesson link doesn't take the week" do
      create_confirmed(learner: :marcus, starts_at: t("2027-01-11 19:00"), ends_at: t("2027-01-11 20:00"),
                       status: "waiting_for_student", created_via: "payment_link")
      made = Series::Extend.new(recurring_series(:ravi_mondays), now: t("2026-12-15 03:17"), links_take_time: false).call
      assert made.any? { _1.starts_at == t("2027-01-11 19:00") }
    end
  end
end
