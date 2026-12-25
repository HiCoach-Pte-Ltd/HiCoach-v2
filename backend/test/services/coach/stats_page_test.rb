require "test_helper"

module Coach
  # "Stats" in the Wallet tab (spec, "Earnings dashboard"). Sat 12 Dec 2026, 8:45 am. Ben has nothing
  # in the sample data, so every figure here is the test's own.
  class StatsPageTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:new_coach)
    def stats(period = nil, at: now) = StatsPage.new(coach, period: period, now: at).call

    def lesson(starts, learner: :marcus, minutes: 60, status: "completed", **attributes)
      create_confirmed(learner: learner, starts_at: t(starts), ends_at: t(starts) + minutes.minutes, coach_profile: coach, status: status, **attributes)
    end

    def cancelled(starts, reason, inside: false, by: nil, **options)
      lesson(starts, status: "cancelled", **options).tap do |made|
        Cancellation.create!(lesson: made, reason: reason, inside_window: inside, cancelled_by: by, cancelled_at: now)
      end
    end

    # Mondays, 9 am to 1 pm.
    def open_mondays = coach.weekly_availabilities.create!(weekday: 1, start_minute: 540, end_minute: 780)

    def credit(payer, minutes, expires_on, **attributes)
      give_credit(payer, minutes, expires_on: Date.parse(expires_on), coach_profile: coach, **attributes)
    end

    def parts(hours) = hours[:parts].map { _1.values_at(:label, :line, :percent) }

    test "a coach who has just started" do
      page = stats
      assert_equal [ "2026-12", "December 2026", nil, nil ], page.values_at(:period, :title, :earlier, :later)
      assert_equal({ title: "Your open hours, December so far", line: nil, parts: [], note: "Set your weekly hours in Settings to see how full they are.",
                     opens: "weekly_hours" },
                   page[:hours])
      assert_nil page[:rest]
      assert_nil page[:busy_hours]
      assert_equal [ [ "Cancelled by students", "0" ], [ "You cancelled or were away", "0" ], [ "Cancelled or stopped by weather", "0" ] ], page[:lessons][:rows].map(&:values)
      assert_nil page[:lessons][:note]
      assert_empty page[:contacts]

      open_mondays
      page = stats
      assert_equal "This fills in after your first lesson.", page[:hours][:note]
      assert_equal [ [ "Lessons", "0 h", 0 ], [ "Travel", "0 h", 0 ], [ "Still free", "12 h", 100 ] ], parts(page[:rest]), "14, 21 and 28 December"
    end

    test "open hours are split into lessons, travel and free" do
      open_mondays
      coach.update!(travel_minutes: 30)
      lesson("2026-12-07 10:00")
      lesson("2026-12-14 09:00", status: "confirmed")
      lesson("2026-12-14 10:00", status: "confirmed") # straight after: no travel between them
      page = stats
      assert_equal [ "Your open hours, December so far", "25% taken", nil ], page[:hours].values_at(:title, :line, :note)
      assert_equal [ [ "Lessons", "1 h", 25 ], [ "Travel", "1 h", 25 ], [ "Free", "2 h", 50 ] ], parts(page[:hours])
      assert_equal "Rest of December", page[:rest][:title]
      assert_equal [ [ "Lessons", "2 h", 17 ], [ "Travel", "0.5 h", 4 ], [ "Still free", "9.5 h", 79 ] ], parts(page[:rest])
    end

    test "no travel time is counted for a coach who set none, and Earnings gives the same share" do
      open_mondays
      lesson("2026-12-07 10:00")
      assert_equal [ 25, 0, 75 ], stats[:hours][:parts].map { _1[:percent] }
      assert_equal "25%", MoneyPage.new(coach, now: now).call[:figures].first[:value]
    end

    test "the rest of the month counts weekly lessons not made yet, and leaves out holidays" do
      open_mondays
      RecurringSeries.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), weekday: 1, start_minute: 600,
                              duration_minutes: 60, starts_on: "2026-12-14", status: "active", rate_cents: 8000)
      CoachHoliday.create!(coach_profile: coach, starts_on: "2026-12-28", ends_on: "2026-12-31")
      assert_equal [ [ "Lessons", "2 h", 25 ], [ "Travel", "0 h", 0 ], [ "Still free", "6 h", 75 ] ], parts(stats[:rest])
    end

    test "today is split at now" do
      coach.weekly_availabilities.create!(weekday: 6, start_minute: 465, end_minute: 585) # Saturdays, 7:45 am to 9:45 am
      lesson("2026-12-05 07:45")
      page = stats
      assert_equal [ [ "Lessons", "1 h" ], [ "Travel", "0 h" ], [ "Free", "2 h" ] ], page[:hours][:parts].map { _1.values_at(:label, :line) }
      assert_equal "5 h", page[:rest][:parts].last[:line], "the hour left today, and 19 and 26 December"
    end

    test "a month that is over, and longer periods, with the average month" do
      open_mondays
      lesson("2026-10-05 09:00", minutes: 120) # 2 of 16 hours in October
      lesson("2026-11-02 09:00", minutes: 240) # 4 of 20 in November
      page = stats("2026-11")
      assert_equal [ "Your open hours in November 2026", "20% taken", "Your average month is 16%" ], page[:hours].values_at(:title, :line, :note)
      assert_nil page[:rest]
      assert_equal "Your open hours in the last 3 months", stats("3m")[:hours][:title]
      assert_equal "Your open hours in total", stats("all")[:hours][:title]
    end

    test "an afternoon ends at 5 pm in busy and empty hours, as in lost to weather" do
      coach.weekly_availabilities.create!(weekday: 1, start_minute: 960, end_minute: 1080) # Mondays, 4 pm to 6 pm
      lesson("2026-12-07 17:00")
      busy = stats[:busy_hours]
      assert_equal "Fullest on Monday evenings, emptiest on Monday afternoons.", busy[:summary]
      assert_equal [ [ "4 pm" ], "Monday, 4 pm to 6 pm: booked 50% of the time" ], [ busy[:rows].map { _1[:label] }, busy[:rows][0][:cells][0][:line] ]
    end

    test "busy and empty hours, over 12 weeks for a month" do
      open_mondays
      coach.weekly_availabilities.create!(weekday: 6, start_minute: 1020, end_minute: 1200) # Saturdays, 5 pm to 8 pm
      lesson("2026-11-30 09:00", minutes: 180)
      lesson("2026-12-07 10:00")
      busy = stats[:busy_hours]
      assert_equal "How often each open hour was booked, in the 12 weeks to 12 Dec.", busy[:note]
      assert_equal "Fullest on Monday mornings, emptiest on Monday afternoons.", busy[:summary]
      assert_equal [ "8 am", "10 am", "12 pm", "2 pm", "4 pm", "6 pm" ], busy[:rows].map { _1[:label] }
      assert_equal [ 7 ], busy[:rows].map { _1[:cells].size }.uniq
      assert_equal({ level: 2, line: "Monday, 8 am to 10 am: booked 50% of the time" }, busy[:rows][0][:cells][0])
      assert_equal({ level: 3, line: "Monday, 10 am to 12 pm: booked 75% of the time" }, busy[:rows][1][:cells][0])
      assert_equal({ level: 0, line: "Monday, 12 pm to 2 pm: never booked" }, busy[:rows][2][:cells][0])
      assert_equal [ nil ] * 7, busy[:rows][3][:cells]
      assert_equal({ level: 0, line: "Saturday, 6 pm to 8 pm: never booked" }, busy[:rows][5][:cells][5])

      assert_equal "Monday, 10 am to 12 pm: always booked", stats("2026-11")[:busy_hours][:rows][1][:cells][0][:line], "up to 30 November"
      assert_equal "How often each open hour was booked, in the last 3 months.", stats("3m")[:busy_hours][:note]
    end

    test "nothing stands out in a week that is the same all over" do
      open_mondays
      lesson("2026-12-07 09:00", minutes: 240)
      assert_nil stats[:busy_hours][:summary]
    end

    test "how lessons went" do
      lesson("2026-11-10 17:00")
      cancelled("2026-12-01 17:00", "weather")
      cancelled("2026-12-02 17:00", "student")
      cancelled("2026-12-03 17:00", "student", inside: true) # charged, and still cancelled by the student
      cancelled("2026-12-04 17:00", "student_holiday")
      cancelled("2026-12-05 17:00", "coach", by: coach.user)
      cancelled("2026-12-06 17:00", "failed_hold")
      cancelled("2026-12-06 18:00", "series_cancelled") # its weekly lesson ended with it: not the coach's doing
      cancelled("2026-12-07 17:00", "no_answer_from_student")
      WeatherReport.create!(lesson: lesson("2026-12-08 17:00"), reported_by: coach.user, stopped_at: t("2026-12-08 17:45"), step_minutes: 15,
                            played_minutes: 45, unplayed_minutes: 15, reported_at: t("2026-12-08 17:50"))
      assert_equal [ [ "Cancelled by students", "3" ], [ "You cancelled or were away", "1" ], [ "Cancelled or stopped by weather", "2" ] ], stats[:lessons][:rows].map(&:values)
      assert_equal %w[0 0 0], stats("2026-11")[:lessons][:rows].map { _1[:line] }
    end

    test "lessons cancelled in the old app aren't counted" do
      [ cancelled("2026-12-02 17:00", "student"), cancelled("2026-12-05 17:00", "coach", by: coach.user) ].each do |lesson|
        V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: now + 1.hour)
      end
      cancelled("2026-12-06 17:00", "coach", by: coach.user)
      assert_equal [ [ "Cancelled by students", "0" ], [ "You cancelled or were away", "1" ], [ "Cancelled or stopped by weather", "0" ] ], stats[:lessons][:rows].map(&:values)
    end

    test "the lessons a student missed, in the month they were booked for" do
      missed = [ lesson("2026-12-01 17:00"), lesson("2026-12-02 17:00", status: "confirmed"), lesson("2026-11-10 17:00"),
                 cancelled("2026-12-03 17:00", "student", inside: true) ] # a cancelled one isn't counted
      missed.each { _1.update!(student_no_show_at: _1.starts_at) }
      lesson("2026-10-06 17:00")
      lessons(:marcus_today).update!(student_no_show_at: t("2026-12-12 09:10")) # Daniel's
      assert_equal [ "Student didn't show up", "2" ], stats[:lessons][:rows].last.values
      assert_equal [ "Student didn't show up", "1" ], stats("2026-11")[:lessons][:rows].last.values
      assert_equal [ "Cancelled or stopped by weather", "0" ], stats("2026-10")[:lessons][:rows].last.values, "no row for a month with none recorded"
    end

    test "a coach with a group class in the period reads where classes count" do
      lesson("2026-11-10 17:00") # so that November can be picked
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-05 09:00"), ends_at: t("2026-12-05 10:00"),
                                       location_name: "Farrer Park", capacity: 4, rates: { "1" => 5_000 }, status: "cancelled", cancelled_reason: "coach",
                                       cancelled_at: t("2026-12-04 09:00"))
      assert_equal "Group classes count in your open hours and in busy and empty hours, but not in the other numbers on this page.", stats[:lessons][:note]
      assert_equal %w[0 0 0], stats[:lessons][:rows].map { _1[:line] }
      assert_nil stats("2026-11")[:lessons][:note]

      group_class.update!(coach_profile: coach_profiles(:daniel))
      assert_nil stats[:lessons][:note], "another coach's class"
    end

    test "how quickly requests were answered" do
      [ 15, 45, 120 ].each_with_index do |minutes, i|
        asked = create_request(learner: :marcus, starts_at: t("2027-01-0#{i + 5} 07:00"), ends_at: t("2027-01-0#{i + 5} 08:00"), coach_profile: coach,
                               created_at: t("2026-12-11 11:00"))
        LessonEvent.record!(asked, "declined", at: t("2026-12-11 11:00") + minutes.minutes, user: coach.user)
      end
      late = create_request(learner: :priya, starts_at: t("2027-01-08 07:00"), ends_at: t("2027-01-08 08:00"), coach_profile: coach, created_at: t("2026-12-10 11:00"))
      LessonEvent.record!(late, "expired", at: t("2026-12-11 11:00"))
      create_request(learner: :priya, starts_at: t("2027-01-09 07:00"), ends_at: t("2027-01-09 08:00"), created_at: t("2026-12-10 11:00")) # Daniel's

      page = stats
      assert_equal [ [ "You usually answer requests in", "45 min" ], [ "Requests not answered in time", "1" ] ], page[:lessons][:rows].first(2).map(&:values)
      assert_equal "10 pm to 10 am doesn't count in your answer time, unless you answer at night.", page[:lessons][:note]

      GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-05 09:00"), ends_at: t("2026-12-05 10:00"),
                         location_name: "Farrer Park", capacity: 4, rates: { "1" => 5_000 })
      assert_equal "Group classes count in your open hours and in busy and empty hours, but not in the other numbers on this page. 10 pm to 10 am doesn't count in your answer time, unless you answer at night.", stats[:lessons][:note]
    end

    test "credit that ends within 30 days is a reason to get in touch, credit that ends later isn't" do
      travel_to now
      credit(users(:priya), 60, "2027-01-11")
      credit(users(:marcus), 60, "2027-01-12")
      assert_equal [ [ "Priya Lim", "1 h of credit, ends 11 Jan" ] ], stats[:contacts].map { _1.values_at(:name, :line) }
    end

    test "students to get in touch with, the most urgent first and each once" do
      travel_to now
      lesson("2026-11-02 17:00", learner: :priya)
      lesson("2025-11-02 17:00", learner: :alex)
      lesson("2026-12-01 17:00", learner: :marcus)
      lesson("2026-12-02 17:00", learner: :ravi_nair)
      given_back = [ 3, 4 ].map { lesson("2026-12-0#{_1} 17:00", learner: :ravi_nair) }
      credit(users(:ravi_nair), 120, "2027-01-04", source: "weather", lesson: given_back.first)
      credit(users(:ravi_nair), 60, "2027-01-04", source: "waiver", lesson: given_back.last)
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 2, price_cents: 16_000)
      purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: users(:marcus), hours: 2, price_cents: 16_000,
                                         expiry_weeks: 52, payout: "per_lesson")
      CoachStudent.find_or_create_by!(coach_profile: coach, payer: users(:marcus), learner: learners(:marcus)) { _1.joined_on = Date.new(2026, 12, 1) }
      ::Packages::Buy.grant(purchase, charged_cents: 0, now: now)

      assert_equal [ [ "Ravi Nair", "3 h of credit, ends 4 Jan", "message" ], [ "Marcus Tan", "2 h left in the package", "send_package" ],
                     [ "Priya Lim", "Last lesson 2 Nov", "message" ], [ "Alex Tan", "Last lesson 2 Nov 2025", "message" ] ],
                   stats[:contacts].map { _1.values_at(:name, :line, :action) }
      assert_equal [ learners(:marcus).id, users(:marcus).id ], stats[:contacts].second.values_at(:learner_id, :payer_id)

      # Nothing can be sent to someone who has left, so they are nobody to get in touch with.
      users(:priya).update_columns(closed_at: now)
      users(:ravi_nair).update_columns(switched_off_at: now)
      assert_equal [ "Marcus Tan", "Alex Tan" ], stats[:contacts].map { _1[:name] }
    end
  end
end
