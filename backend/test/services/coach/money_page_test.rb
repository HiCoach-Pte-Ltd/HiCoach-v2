require "test_helper"

module Coach
  # "Earnings" in the Wallet tab (spec, "Earnings dashboard"). Sat 12 Dec 2026, 8:45 am. Ben has no
  # lessons or earnings in the sample data, so every figure here is the test's own. An S$80 lesson pays
  # the coach S$76.12.
  class MoneyPageTest < ActiveSupport::TestCase
    LESSON = 7_612

    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:new_coach)
    def money(period = nil, at: now) = MoneyPage.new(coach, period: period, now: at).call

    def lesson(starts, learner: :marcus, minutes: 60, status: "completed", **attributes)
      create_confirmed(learner: learner, starts_at: t(starts), ends_at: t(starts) + minutes.minutes, coach_profile: coach, status: status, **attributes)
    end

    # A lesson that went ahead and was charged.
    def taught(starts, cents: LESSON, **options)
      lesson(starts, **options).tap { CoachEarning.create!(coach_profile: coach, lesson: _1, amount_cents: cents, source: "lesson_charge", earned_at: _1.ends_at) }
    end

    def cancelled(starts, reason, inside: false, by: nil, waived: nil, **options)
      made = lesson(starts, status: "cancelled", **options)
      Cancellation.create!(lesson: made, reason: reason, inside_window: inside, cancelled_by: by, cancelled_at: now, waived_minutes: waived,
                           waived_at: (now if waived), waived_by: (coach.user if waived))
      made
    end

    def weekly(learner: :marcus, weekday: 3, starts_on: "2026-12-16")
      person = learners(learner)
      RecurringSeries.create!(coach_profile: coach, sport: sports(:tennis), learner: person, payer: person.user, weekday: weekday, start_minute: 1020,
                              duration_minutes: 60, starts_on: starts_on, status: "active", rate_cents: 8000)
    end

    test "a coach who has earned nothing yet" do
      page = money
      assert_equal [ "2026-12", "December 2026", nil, nil ], page.values_at(:period, :title, :earlier, :later)
      assert_equal({ label: "Month to date", line: "S$0", more_line: nil }, page[:headline])
      assert_equal [ [ "0", "hours taught" ], [ "0", "lessons given" ] ], page[:figures].map(&:values)
      assert_empty page[:trend][:points]
      assert_nil page[:average]
      assert_equal [ "Nothing lost this month", nil, [], [] ], page[:lost].values_at(:title, :classes_line, :reasons, :lessons)
      assert_equal [ [], [], [] ], page[:top_students].values.map { _1[:rows] }
      assert_nil page[:next_month]
    end

    test "a group class counts for the time played, as a lesson does, and not at all when the coach didn't come" do
      group_class = lambda do |starts_at, learners, **attributes|
        made = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour, capacity: 4,
                                  min_students: 2, location_name: "Kallang Tennis Centre", cancellation_window_hours: 24,
                                  rates: [ 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 6000 } }, **attributes)
        learners.map { GroupClassPlace.create!(group_class: made, learner: learners(_1), payer: users(:lisa), status: "confirmed") }
      end
      missed = ->(place) { NoShowReport.create!(group_class_place: place, reported_by: users(:lisa), reported_at: place.group_class.starts_at + 15.minutes, status: "accepted") }
      figures = -> { money[:figures].map(&:values) }

      group_class.("2026-12-01 09:00", %i[chloe priya], weather_stopped_at: t("2026-12-01 09:20"), weather_played_minutes: 30)
      assert_equal [ [ "0.5", "hours taught" ], [ "1", "lesson given" ] ], figures.call
      # The half hour weather took isn't in "Nothing lost", which says so.
      assert_equal [ "Nothing lost this month", "Group classes aren't counted here." ], money[:lost].values_at(:title, :classes_line)

      missed.(group_class.("2026-12-02 09:00", %i[chloe priya]).first)
      assert_equal [ [ "0.5", "hours taught" ], [ "1", "lesson given" ] ], figures.call
    end

    test "a thousand hours or more has a comma" do
      assert_equal [ "999", "1,000", "1,250.5" ], [ 999, 1000, 1250.5 ].map { TaughtTime.hours(_1 * 60) }
      assert_equal "1,250 h 30 min", Copy.duration(1250 * 60 + 30)
    end

    test "this month: earned, expected, hours and lessons, and the way to the month before" do
      taught("2026-11-10 17:00")
      taught("2026-12-01 17:00")
      taught("2026-12-02 17:00", minutes: 90, cents: 11_468)
      lesson("2026-12-20 17:00", status: "confirmed")
      page = money
      assert_equal({ label: "Month to date", line: "S$190.80", more_line: "S$76.12 more expected" }, page[:headline])
      assert_equal [ [ "2.5", "hours taught" ], [ "2", "lessons given" ] ], page[:figures].map(&:values)
      assert_equal({ key: "2026-11", label: "November 2026" }, page[:earlier])
      assert_nil page[:later]
      assert_equal [ "This month", "Last 3 months", "Last 12 months", "2026", "All time" ], page[:choices].map { _1[:label] }
      assert_equal [ [ "Nov", 7_612 ], [ "Dec", 19_080 ] ], page[:trend][:points].map { _1.values_at(:label, :cents) }
    end

    test "a month that is over, and longer periods" do
      taught("2026-11-10 17:00")
      taught("2026-12-01 17:00")
      lesson("2026-12-20 17:00", status: "confirmed")
      page = money("2026-11")
      assert_equal({ label: "Earned in November 2026", line: "S$76.12", more_line: nil }, page[:headline])
      assert_equal({ key: "2026-12", label: "December 2026" }, page[:later])
      assert_nil page[:next_month]
      assert_equal [ "Nov" ], page[:trend][:points].map { _1[:label] }, "nothing after the month shown"

      assert_equal({ label: "Earned in the last 3 months", line: "S$152.24", more_line: "S$76.12 more expected this month" }, money("3m")[:headline])
      assert_equal "Earned in 2026", money("2026")[:headline][:label]
      assert_equal "Earned in total", money("all")[:headline][:label]
      [ "2026-10", "2027-01", "2025", "rubbish" ].each { assert_equal "2026-12", money(_1)[:period], _1 }
    end

    test "the share of open hours taken leaves out holidays and busy times" do
      coach.weekly_availabilities.create!(weekday: 1, start_minute: 540, end_minute: 780) # Mondays, 9 am to 1 pm
      taught("2026-11-30 09:00")
      taught("2026-12-07 09:00")
      taught("2026-12-07 10:00")
      taught("2026-12-08 10:00") # outside the open hours
      assert_equal({ value: "50%", label: "of open hours taken" }, money[:figures].first)

      CalendarConnection.create!(user: coach.user, google_account: "ben@gmail.example")
                        .calendar_busy_blocks.create!(starts_at: t("2026-12-07 10:30"), ends_at: t("2026-12-07 12:00"))
      assert_equal "67%", money[:figures].first[:value], "11 to 12 was busy; a lesson in a busy time still counts"

      assert_equal "25%", money("2026-11")[:figures].first[:value]
      CoachHoliday.create!(coach_profile: coach, starts_on: "2026-11-30", ends_on: "2026-11-30")
      assert_equal "hour taught", money("2026-11")[:figures].first[:label], "no open hours left in November"
    end

    test "the average month leaves this month out" do
      taught("2026-08-04 17:00")
      taught("2026-09-01 17:00")
      taught("2026-11-03 17:00", minutes: 90, cents: 11_468)
      taught("2026-12-01 17:00")
      average = money[:average]
      assert_equal [ "Last 3", "All 4" ], average[:columns]
      assert_equal [ [ "Earned", [ "S$64", "S$67" ] ], [ "Hours taught", [ "0.8", "0.9" ] ], [ "Lessons", [ "1", "1" ] ] ],
                   average[:rows].map { _1.values_at(:label, :values) }
    end

    test "what a coach earned in the old app isn't known: the page says so and leaves those months out of the average" do
      V1Import.create!(v1_table: "coaches", v1_id: SecureRandom.uuid, v2_table: "coach_profiles", v2_id: coach.id, created_at: t("2026-10-10 01:00"))
      lesson("2026-10-06 17:00", paid_in_old_app: true)
      taught("2026-11-24 17:00")
      lesson("2026-12-20 17:00", status: "confirmed")
      assert_equal [ [ "Earned", [ "S$76" ] ], [ "Hours taught", [ "1" ] ], [ "Lessons", [ "1" ] ] ], money[:average][:rows].map { _1.values_at(:label, :values) }
      assert_equal "S$76.12 more expected", money[:headline][:more_line]
      assert_equal "S$76.12 more expected this month. What you earned in the old app isn't counted here.", money("3m")[:headline][:more_line]
      assert_equal "What you earned in the old app isn't counted here.", money("2026-10")[:headline][:more_line]
    end

    test "what was lost, by reason, with the lessons behind it" do
      taught("2026-11-10 17:00")
      cancelled("2026-12-01 17:00", "weather")
      cancelled("2026-12-02 17:00", "student")
      cancelled("2026-12-03 17:00", "coach", by: coach.user)
      cancelled("2026-12-04 17:00", "failed_hold")
      cancelled("2026-12-05 17:00", "student", inside: true, waived: 30)
      cancelled("2026-12-06 17:00", "student", inside: true) # charged: not a loss
      cancelled("2026-12-07 17:00", "another_booking_accepted")
      cancelled("2026-11-11 17:00", "weather", learner: :priya)
      stopped = lesson("2026-12-08 17:00")
      WeatherReport.create!(lesson: stopped, reported_by: coach.user, stopped_at: t("2026-12-08 17:45"), step_minutes: 15, played_minutes: 45,
                            unplayed_minutes: 15, reported_at: t("2026-12-08 17:50"))

      lost = money[:lost]
      assert_equal "Lost this month: S$361.57", lost[:title]
      assert_equal [ [ "Weather", "S$95.15" ], [ "Student cancelled in time", "S$76.12" ], [ "You cancelled or were away", "S$76.12" ],
                     [ "Payment couldn't be held", "S$76.12" ], [ "Late cancellation you waived", "S$38.06" ] ],
                   lost[:reasons].map { _1.values_at(:label, :line) }
      # Weather and a waiver count time the coach is paid for, and say why; the others don't.
      assert_equal %w[weather waived], lost[:reasons].select { _1[:note] }.map { _1[:key] }
      assert_equal LostLessons::STILL_PAID, lost[:reasons].first[:note]
      assert_equal [ { label: "Nov", long_label: "November 2026", cents: LESSON, by_reason: { "weather" => LESSON } },
                     { label: "Dec", long_label: "December 2026", cents: 36_157,
                       by_reason: { "weather" => 9_515, "student" => LESSON, "coach" => LESSON, "card" => LESSON, "waived" => 3_806 } } ], lost[:months]
      assert_equal 6, lost[:lessons].size
      assert_equal({ lesson_id: stopped.id, when: "Tue 8 Dec, 5:00 pm", learner_name: "Marcus Tan", reason: "Weather", line: "S$19.03" }, lost[:lessons].first)
    end

    test "a lost lesson is worth its price and its distance charge, after HiCoach's fee" do
      taught("2026-12-01 17:00")
      lost = cancelled("2026-12-02 17:00", "student", surcharge_cents: 1_000)
      assert_equal "Lost this month: #{Copy.money(lost.fee.coach_receives_cents(9_000))}", money[:lost][:title]
    end

    test "a lesson cancelled in the old app isn't lost, and one moved while still to come is" do
      taught("2026-12-01 17:00")
      moved = ->(lesson) { V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: t("2026-12-05 01:00")) }
      in_v1 = cancelled("2026-12-20 17:00", "student")
      in_v1.cancellation.update!(cancelled_at: t("2026-12-04 17:00"))
      moved[in_v1]
      assert_equal "Nothing lost this month", money[:lost][:title]

      moved[cancelled("2026-12-21 17:00", "student")]
      assert_equal "Lost this month: S$76.12", money[:lost][:title]
    end

    test "a link the coach took back was never booked" do
      taught("2026-12-01 17:00")
      link = lesson("2026-12-20 17:00", status: "waiting_for_student")
      LessonLinks::Close.call(link, kind: "link_withdrawn", now: now, by: coach.user)
      assert_equal "Nothing lost this month", money[:lost][:title]
    end

    test "a week left out before its lesson was made counts once" do
      taught("2026-12-01 17:00")
      series = weekly
      SeriesWeek.create!(recurring_series: series, usual_starts_at: t("2026-12-23 17:00"), status: "skipped", reason: "student_holiday")
      assert_equal [ [ "Student's holiday", "S$76.12" ] ], money[:lost][:reasons].map { _1.values_at(:label, :line) }
      assert_nil money[:lost][:lessons].sole[:lesson_id]
      cancelled("2026-12-23 17:00", "student", recurring_series: series, series_usual_starts_at: t("2026-12-23 17:00"))
      assert_equal "Lost this month: S$76.12", money[:lost][:title]
    end

    test "credit from a package is lost at the package's price an hour" do
      taught("2026-12-01 17:00")
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 100_000)
      purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: users(:marcus), hours: 10,
                                         price_cents: 100_000, expiry_weeks: 52, payout: "per_lesson")
      ::Packages::Buy.grant(purchase, charged_cents: 100_000, now: t("2026-12-02 10:00"))
      travel_to now
      booked = lesson("2026-12-22 17:00", minutes: 90, status: "confirmed")
      assert_equal 90, booked.reload.reserved_credit_minutes
      Cancellation.create!(lesson: booked, reason: "student", inside_window: false, cancelled_at: now)
      booked.update!(status: "cancelled")
      # The spec's example: S$1,000 for 10 hours is S$95.85 an hour after the fee, so 90 minutes is S$143.77.
      assert_equal "Lost this month: S$143.77", money[:lost][:title]
    end

    test "credit given back for an earlier lesson is worth what an hour of that lesson paid" do
      dearer = taught("2026-12-01 17:00", rate_cents: 10_000)
      travel_to now
      give_credit(users(:marcus), 60, coach_profile: coach, source: "waiver", lesson: dearer)
      booked = lesson("2026-12-22 17:00", status: "confirmed")
      assert_equal 60, booked.reload.reserved_credit_minutes
      Cancellation.create!(lesson: booked, reason: "student", inside_window: false, cancelled_at: now)
      booked.update!(status: "cancelled")
      assert_equal "Lost this month: #{Copy.money(dearer.fee.coach_receives_cents(10_000))}", money[:lost][:title]
    end

    test "the top students by earnings, with everyone else and whole-number shares" do
      %i[marcus chloe priya alex ravi_nair sarah_chen].each_with_index do |learner, i|
        taught("2026-12-0#{i + 1} 17:00", learner: learner, cents: 10_000 - i * 1_000, payer: learners(learner).user || users(:lisa))
      end
      earnings = money[:top_students][:earnings]
      assert_equal [ "Marcus Tan", "Chloe", "Priya Lim", "Alex Tan", "Ravi Nair" ], earnings[:rows].map { _1[:name] }
      assert_equal [ "S$100", 22 ], earnings[:rows].first.values_at(:line, :percent)
      assert_equal({ cents: 5_000, line: "S$50", percent: 11 }, earnings[:everyone_else])
    end

    test "two top students of one name say when their last lesson was, and nobody else does" do
      learners(:priya).update!(name: "Chloe")
      taught("2026-12-01 17:00", learner: :chloe, cents: 9_000, payer: users(:lisa))
      taught("2026-12-02 17:00", learner: :priya, cents: 8_000)
      taught("2026-12-03 17:00", learner: :marcus, cents: 7_000)
      rows = money[:top_students][:earnings][:rows]
      assert_equal [ [ "Chloe", "Last lesson Tue 1 Dec" ], [ "Chloe", "Last lesson Wed 2 Dec" ], [ "Marcus Tan", nil ] ], rows.map { _1.values_at(:name, :note) }
      assert_equal %i[name cents line percent], rows.last.keys
    end

    test "the students who cancel most need 5 booked lessons, and weather isn't held against them" do
      (1..4).each { taught("2026-12-0#{_1} 17:00") }
      cancelled("2026-12-05 17:00", "weather")
      cancelled("2026-12-06 17:00", "student")
      cancelled("2026-12-07 17:00", "student", inside: true)
      cancelled("2026-12-08 17:00", "request_withdrawn")
      (1..4).each { taught("2026-12-0#{_1} 19:00", learner: :priya) }
      assert_equal [ { name: "Marcus Tan", line: "2 of 7, 1 late", percent: 29 } ], money[:top_students][:cancelled][:rows]

      # The lessons of 1 and 2 Dec, and the one cancelled for 6 Dec, were over in the old app: 5 are left.
      cancelled("2026-12-09 17:00", "student")
      Lesson.where(coach_profile: coach, learner: learners(:marcus), starts_at: [ t("2026-12-01 17:00"), t("2026-12-02 17:00"), t("2026-12-06 17:00") ]).each do |lesson|
        lesson.cancellation&.update!(cancelled_at: t("2026-12-05 12:00"))
        V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: t("2026-12-06 01:00"))
      end
      assert_equal [ { name: "Marcus Tan", line: "2 of 5, 1 late", percent: 40 } ], money[:top_students][:cancelled][:rows]
    end

    test "how long packages last, and how far the ones still going are" do
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 2, price_cents: 16_000)
      buy = lambda do |who|
        purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: users(who), hours: 2,
                                           price_cents: 16_000, expiry_weeks: 52, payout: "per_lesson")
        CoachStudent.create!(coach_profile: coach, payer: users(who), learner: learners(who), joined_on: "2026-11-01")
        ::Packages::Buy.grant(purchase, charged_cents: 0, now: t("2026-11-20 10:00"))
      end
      %i[marcus priya].each(&buy)
      travel_to now
      [ [ "2026-12-01 17:00", :marcus ], [ "2026-12-04 17:00", :marcus ], [ "2026-12-02 17:00", :priya ] ].each do |starts, who|
        lesson(starts, learner: who, status: "confirmed").update!(status: "completed")
      end
      packages = money[:top_students][:packages]
      assert_equal [ { name: "Marcus Tan", line: "14 days", days: 14 } ], packages[:rows]
      assert_equal [ "Priya: 1 of 2 hours in 4 weeks" ], packages[:lines]

      # Two students of one name keep a row each: 14 days and 27, not one row of 21.
      lesson("2026-12-17 17:00", learner: :priya, status: "confirmed").update!(status: "completed")
      learners(:priya).update!(name: "Marcus Tan")
      assert_equal [ [ "Marcus Tan", "14 days", "Last lesson Fri 4 Dec" ], [ "Marcus Tan", "27 days", "Last lesson Thu 17 Dec" ] ],
                   money(at: t("2026-12-18 09:00"))[:top_students][:packages][:rows].map { _1.values_at(:name, :line, :note) }
    end

    test "next month: weekly lessons whose weeks aren't made yet, other lessons, less students' holidays" do
      weekly # Wed 6, 13, 20 and 27 Jan
      lesson("2027-01-09 10:00", learner: :priya, status: "confirmed")
      StudentHoliday.create!(learner: learners(:marcus), starts_on: "2027-01-10", ends_on: "2027-01-15", set_by: users(:marcus))
      forecast = money[:next_month]
      assert_equal [ "2027-01", "January looks like S$304.48" ], forecast.values_at(:month, :title)
      assert_equal [ [ "Weekly lessons", "S$304.48" ], [ "Other lessons and classes", "S$76.12" ], [ "Students on holiday", "-S$76.12" ] ],
                   forecast[:rows].map { _1.values_at(:label, :line) }
      assert_equal "Marcus is away for part of January.", forecast[:note]

      CoachHoliday.create!(coach_profile: coach, starts_on: "2027-01-18", ends_on: "2027-01-31")
      assert_equal "January looks like S$152.24", money[:next_month][:title]
    end

    test "another coach's lessons and money count for nothing" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-03 17:00"), ends_at: t("2026-12-03 18:00"), status: "completed")
      assert_equal "S$0", money[:headline][:line]
      assert_equal "0", money[:figures].last[:value]
    end
  end
end
