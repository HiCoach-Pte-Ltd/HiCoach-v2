require "test_helper"

module StudentHolidays
  # Removing a student's holiday, or changing its dates (spec, "Student holidays and skipped weeks",
  # 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter Chloe's Saturday 11:00 am
  # lessons with Daniel. Lessons are made for today, Sat 19 Dec and Sat 2 Jan; Sat 26 Dec is skipped
  # for Daniel's own holiday, and Sat 9 Jan isn't made yet. Lisa has set Chloe's holiday, Sat 19 Dec
  # to Sat 9 Jan, and changes her mind the next morning.
  class ChangeTest < ActiveSupport::TestCase
    def set_at = t("2026-12-12 08:45")
    def now = t("2026-12-13 10:00")
    def coach = coach_profiles(:daniel)
    def daniel = users(:daniel)
    def lisa = users(:lisa)
    def chloe = learners(:chloe)
    def series = recurring_series(:chloe_saturdays)
    def dec_19 = lessons(:chloe_dec_19)
    def jan_2 = lessons(:chloe_jan_2)
    def day(text) = Date.iso8601(text)

    def set(user = lisa, who = [ chloe ], from: "2026-12-19", to: "2027-01-09", at: set_at)
      Set.new(user, learners: who, starts_on: day(from), ends_on: day(to), now: at).call.sole
    end

    def change(holiday, to: nil, by: lisa, at: now)
      Change.new(holiday, by: by, now: at, dates: to && to.map { day(_1) })
    end

    def refusal(...) = assert_raises(::Requests::Refused) { change(...).call }
    def skipped = SeriesWeek.where(recurring_series: series, status: "skipped").order(:usual_starts_at)
    def skipped_days(reason) = skipped.where(reason: reason).map { _1.usual_starts_at.in_time_zone.to_date.iso8601 }
    def told(kind = "student_holiday_removed") = Notification.where(kind: kind)

    test "the review lists what comes back, and changes nothing" do
      holiday = set
      assert_no_difference([ "StudentHoliday.count", "Cancellation.count", "SeriesWeek.count", "Notification.count", "Lesson.count" ]) do
        preview = change(holiday).preview
        assert_equal [ [ dec_19, t("2026-12-19 11:00") ], [ jan_2, t("2027-01-02 11:00") ], [ nil, t("2027-01-09 11:00") ] ],
                     preview.back.map { [ _1.lesson, _1.starts_at ] }
        assert_empty preview.staying
        assert_equal [ coach ], preview.coaches
        assert_nil preview.after
      end
      assert_equal "cancelled", dec_19.reload.status
    end

    test "removing it books the weekly lessons again and makes the week that was never made" do
      holiday = set
      done = change(holiday).call
      assert_equal 0, StudentHoliday.count
      [ dec_19, jan_2 ].each do |lesson|
        assert_equal [ "confirmed", nil ], [ lesson.reload.status, lesson.cancellation ]
      end
      assert_empty skipped_days("student_holiday")
      # Daniel's own holiday still skips Sat 26 Dec.
      assert_equal [ "2026-12-26" ], skipped_days("holiday")
      made = series.lessons.find_by!(starts_at: t("2027-01-09 11:00"))
      assert_equal [ "confirmed", lisa ], [ made.status, made.payer ]
      assert_equal series, Series::Holds.holder(coach, t("2027-01-16 11:00"), t("2027-01-16 12:00"))
      assert_equal 3, done.back.size
      assert_empty StudentHolidays.upcoming(lisa, now: now)
    end

    test "a weekly lesson that moved to another day meanwhile comes back on its new day" do
      holiday = travel_to(set_at) { set(from: "2027-01-02", to: "2027-01-03") }
      travel_to(set_at + 1.hour) { move_to_fridays }
      done = travel_to(now) { change(holiday).call }
      assert_equal [ [ jan_2, t("2027-01-01 11:00") ] ], done.back.map { [ _1.lesson, _1.starts_at ] }
      assert_equal [ "confirmed", t("2027-01-01 11:00"), t("2027-01-01 12:00") ], jan_2.reload.values_at(:status, :starts_at, :ends_at)
      assert_empty SeriesWeek.where(recurring_series: series, usual_starts_at: t("2027-01-02 11:00"))
      assert_equal %w[2027-01-01], told.sole.data["back_dates"]
    end

    test "a week too far ahead to have a lesson is on again on its new day too" do
      holiday = travel_to(set_at) { set(from: "2027-01-16", to: "2027-01-17") }
      travel_to(set_at + 1.hour) { move_to_fridays }
      done = travel_to(now) { change(holiday).call }
      assert_equal [ [ nil, t("2027-01-15 11:00") ] ], done.back.map { [ _1.lesson, _1.starts_at ] }
      assert_empty SeriesWeek.where(recurring_series: series, usual_starts_at: t("2027-01-16 11:00"))
    end

    test "shortened to end before its old day, with its new day still inside: it says so, and comes back with the rest" do
      holiday = travel_to(set_at) { set(from: "2027-01-01", to: "2027-01-03") }
      travel_to(set_at + 1.hour) { move_to_fridays }
      done = travel_to(now) { change(holiday, to: %w[2027-01-01 2027-01-01]).call }
      assert_equal [ [ jan_2, "new_day" ] ], done.staying.map { [ _1.lesson, _1.why ] }
      assert_equal "Stays cancelled: the weekly lesson's new day that week is still in the holiday.",
                   Student::HolidayChangeReview.new(done, lisa, now: now).send(:staying_lines).sole.last.detail
      travel_to(now + 1.hour) { change(holiday.reload, at: now + 1.hour).call }
      assert_equal [ "confirmed", t("2027-01-01 11:00") ], jan_2.reload.values_at(:status, :starts_at)
    end

    test "a week that had been moved on its own before the holiday keeps its own time" do
      jan_2.update!(starts_at: t("2027-01-03 15:00"), ends_at: t("2027-01-03 16:00"))
      SeriesWeek.create!(recurring_series: series, usual_starts_at: t("2027-01-02 11:00"), status: "moved", reason: "coach_choice",
                         starts_at: jan_2.starts_at, ends_at: jan_2.ends_at, lesson: jan_2)
      holiday = travel_to(set_at) { set(from: "2027-01-02", to: "2027-01-03") }
      travel_to(set_at + 1.hour) { move_to_fridays }
      travel_to(now) { change(holiday).call }
      assert_equal [ "confirmed", t("2027-01-03 15:00") ], jan_2.reload.values_at(:status, :starts_at)
    end

    def move_to_fridays
      Admin::ChangeLesson.call(dec_19, by: User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: []), now: Time.current,
                                       reason: "Both agreed", starts_at: t("2026-12-18 11:00"), scope: "all_later")
    end

    test "Daniel is told once, with the dates that are back on" do
      change(set).call
      note = told.sole
      assert_equal daniel, note.user
      assert_equal({ "was_starts_on" => "2026-12-19", "was_ends_on" => "2027-01-09", "starts_on" => nil, "ends_on" => nil,
                     "changed_by_name" => "Lisa Moh", "learner_names" => [ "Chloe" ],
                     "back_dates" => %w[2026-12-19 2027-01-02 2027-01-09], "back_classes" => [],
                     "lessons" => [], "skipped_dates" => [], "classes" => [], "to_coach" => true }, note.data)
      assert_not Notification.exists?(kind: "week_skipped")
    end

    test "a lesson less than 24 hours away stays cancelled, and a holiday that has started ends yesterday" do
      holiday = set(from: "2026-12-12", to: "2026-12-19")
      friday_noon = t("2026-12-18 12:00")
      done = change(holiday, at: friday_noon).call
      assert_equal [ day("2026-12-12"), day("2026-12-17") ], [ holiday.reload.starts_on, holiday.ends_on ]
      assert_equal [ [ dec_19, "soon" ] ], done.staying.map { [ _1.lesson, _1.why ] }
      assert_empty done.back
      assert_equal "cancelled", dec_19.reload.status
      assert_equal holiday, dec_19.cancellation.student_holiday
      assert_equal "cancelled", lessons(:chloe_today).reload.status
      assert_empty told
      assert_raises(ActiveRecord::RecordNotFound) { change(holiday, at: friday_noon).call }
      assert_equal "holiday_over", refusal(holiday, to: %w[2026-12-12 2026-12-19], at: friday_noon).code
    end

    test "a late cancellation stays cancelled" do
      holiday = set
      dec_19.cancellation.update!(inside_window: true)
      done = change(holiday).call
      assert_equal [ [ dec_19, "charged" ] ], done.staying.map { [ _1.lesson, _1.why ] }
      assert_equal [ "cancelled", true ], [ dec_19.reload.status, dec_19.cancellation.charged? ]
      assert_nil dec_19.cancellation.student_holiday
      assert_equal "confirmed", jan_2.reload.status
    end

    test "a week whose time Daniel gave to someone else stays skipped, as taken" do
      holiday = set
      other = create_confirmed(learner: :marcus, starts_at: t("2027-01-02 11:00"), ends_at: t("2027-01-02 12:00"))
      done = change(holiday).call
      assert_equal [ [ jan_2, "taken" ] ], done.staying.map { [ _1.lesson, _1.why ] }
      assert_equal [ "cancelled", "confirmed", "confirmed" ], [ jan_2.reload.status, other.reload.status, dec_19.reload.status ]
      assert_equal [ "2027-01-02" ], skipped_days("taken")
      assert_equal %w[2026-12-19 2027-01-09], told.sole.data["back_dates"]
    end

    test "a week Daniel is now away for stays skipped, for his holiday" do
      holiday = set
      away = CoachHoliday.create!(coach_profile: coach, starts_on: day("2027-01-01"), ends_on: day("2027-01-03"), set_at: set_at)
      done = change(holiday).call
      assert_equal [ [ jan_2, "coach_away" ] ], done.staying.map { [ _1.lesson, _1.why ] }
      week = skipped.find_by!(usual_starts_at: t("2027-01-02 11:00"))
      assert_equal [ "holiday", away, "cancelled" ], [ week.reason, week.coach_holiday, jan_2.reload.status ]
    end

    test "two weekly lessons that would come back at the same time: the one that had it does" do
      fridays = RecurringSeries.create!(series.attributes.except("id", "created_at", "updated_at").merge("weekday" => 5, "starts_on" => day("2027-01-01")))
      friday = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2027-01-01 11:00"), ends_at: t("2027-01-01 12:00"))
      friday.update!(recurring_series: fridays, series_usual_starts_at: friday.starts_at)
      holiday = travel_to(set_at) { set(from: "2027-01-01", to: "2027-01-03") }
      # Straight into the table: a change like it is refused while the other weekly lesson holds the time.
      travel_to(set_at + 1.hour) { SeriesPeriod.create!(recurring_series: series, from_on: day("2027-01-02"), offset_minutes: -1440) }
      done = travel_to(now) { change(holiday).call }
      assert_equal [ [ friday ], [ [ jan_2, "taken" ] ] ], [ done.back.filter_map(&:lesson), done.staying.map { [ _1.lesson, _1.why ] } ]
      assert_equal %w[confirmed cancelled], [ friday, jan_2 ].map { _1.reload.status }
    end

    test "a lesson already made that Daniel is away for too comes back once his holiday goes" do
      holiday = travel_to(set_at) { set }
      away = CoachHoliday.create!(coach_profile: coach, starts_on: day("2027-01-01"), ends_on: day("2027-01-03"), set_at: set_at)
      travel_to(now) { change(holiday).call }
      assert_equal "cancelled", jan_2.reload.status
      travel_to(now + 1.hour) { Holidays::Change.new(away.reload, now: Time.current).call }
      assert_equal "confirmed", jan_2.reload.status
    end

    test "a week Daniel's own holiday for Chloe covers too stays skipped until that one goes" do
      holiday = set
      his = Set.new(daniel, learners: [ chloe ], starts_on: day("2027-01-10"), ends_on: day("2027-01-20"), now: set_at, coach: coach).call.sole
      his.update_columns(starts_on: day("2027-01-02"), ends_on: day("2027-01-02"))
      done = change(holiday).call
      assert_equal [ [ jan_2, "away" ] ], done.staying.map { [ _1.lesson, _1.why ] }
      assert_equal [ "cancelled", "confirmed" ], [ jan_2.reload.status, dec_19.reload.status ]
      assert_equal %w[2026-12-19 2027-01-09], told.sole.data["back_dates"]
      change(his.reload, at: now + 1.hour).call
      assert_equal "confirmed", jan_2.reload.status
    end

    test "a week whose time Daniel offered someone in a lesson link stays skipped, as taken" do
      holiday = set
      link = create_confirmed(learner: :marcus, starts_at: t("2027-01-02 11:00"), ends_at: t("2027-01-02 12:00"), status: "waiting_for_student")
      done = change(holiday).call
      assert_equal [ [ jan_2, "taken" ] ], done.staying.map { [ _1.lesson, _1.why ] }
      assert_equal [ "cancelled", "waiting_for_student" ], [ jan_2.reload.status, link.reload.status ]
    end

    test "only a coach waives a late lesson: asked for by the family, it is charged all the same" do
      Set.new(lisa, learners: [ chloe ], starts_on: day("2026-12-12"), ends_on: day("2026-12-12"), now: set_at, waive: true).call
      c = lessons(:chloe_today).reload.cancellation
      assert_equal [ true, nil, nil ], [ c.charged?, c.waived_minutes, c.waived_by ]

      holiday = set(from: "2026-12-21", to: "2026-12-22")
      Change.new(holiday, by: lisa, now: t("2026-12-18 20:00"), dates: [ day("2026-12-19"), day("2026-12-22") ], waive: true).call
      c = dec_19.reload.cancellation
      assert_equal [ true, nil, nil ], [ c.charged?, c.waived_minutes, c.waived_by ]
    end

    test "a one-off lesson stays cancelled: the student books again" do
      alex = users(:alex)
      holiday = set(alex, [ learners(:alex) ], from: "2026-12-14", to: "2026-12-20")
      lesson = create_confirmed(learner: :alex, starts_at: t("2026-12-16 09:00"), ends_at: t("2026-12-16 10:00"))
      Series::SkipWeek.cancel(lesson, holiday: nil, student_holiday: holiday, by: alex, now: set_at)
      done = change(holiday, by: alex).call
      assert_equal [ [ lesson, "one_off" ] ], done.staying.map { [ _1.lesson, _1.why ] }
      assert_equal [ "cancelled", "student_holiday", nil ],
                   [ lesson.reload.status, lesson.cancellation.reason, lesson.cancellation.student_holiday ]
      assert_empty done.coaches
      assert_equal 0, Notification.where(kind: %w[student_holiday_removed student_holiday_changed]).count
    end

    test "shortening it brings back the weeks the new dates leave out" do
      holiday = set
      done = change(holiday, to: %w[2026-12-19 2026-12-26]).call
      assert_equal [ day("2026-12-19"), day("2026-12-26") ], [ holiday.reload.starts_on, holiday.ends_on ]
      assert_equal [ "cancelled", "confirmed" ], [ dec_19.reload.status, jan_2.reload.status ]
      assert_equal [ "2026-12-19" ], skipped_days("student_holiday")
      assert series.lessons.exists?(starts_at: t("2027-01-09 11:00"), status: "confirmed")
      assert_equal [ day("2026-12-19"), day("2026-12-26") ], done.after
      note = told("student_holiday_changed").sole
      assert_equal [ daniel, "2026-12-19", "2026-12-26", %w[2027-01-02 2027-01-09], [] ],
                   [ note.user, *note.data.values_at("starts_on", "ends_on", "back_dates", "lessons") ]
      assert_empty told
    end

    test "lengthening it cancels the lessons in the days added" do
      holiday = set(from: "2026-12-19", to: "2026-12-20")
      assert_equal "confirmed", jan_2.reload.status
      done = change(holiday, to: %w[2026-12-19 2027-01-03]).call
      assert_equal [ day("2026-12-19"), day("2027-01-03") ], [ holiday.reload.starts_on, holiday.ends_on ]
      c = jan_2.reload.cancellation
      assert_equal [ "cancelled", "student_holiday", holiday, lisa, false ],
                   [ jan_2.status, c.reason, c.student_holiday, c.cancelled_by, c.charged? ]
      assert_empty done.back
      assert_equal %w[2026-12-19 2027-01-02], skipped_days("student_holiday")
      note = told("student_holiday_changed").sole
      assert_equal [ [], [ "2027-01-02T11:00:00+08:00" ] ], [ note.data["back_dates"], note.data["lessons"].map { _1["starts_at"] } ]
    end

    test "moving it to other dates brings back the old weeks and cancels the new ones" do
      holiday = set(from: "2026-12-19", to: "2026-12-20")
      change(holiday, to: %w[2027-01-01 2027-01-03]).call
      assert_equal [ "confirmed", "cancelled" ], [ dec_19.reload.status, jan_2.reload.status ]
      note = told("student_holiday_changed").sole
      assert_equal [ %w[2026-12-19], 1, "2026-12-19", "2027-01-01" ],
                   [ note.data["back_dates"], note.data["lessons"].size, note.data["was_starts_on"], note.data["starts_on"] ]
    end

    test "dates that can't be a holiday, a first day that has passed and another holiday's days are refused" do
      holiday = set
      assert_equal "invalid_date", refusal(holiday, to: %w[2026-12-20 2026-12-19]).code
      assert_equal "invalid_date", refusal(holiday, to: %w[2026-12-12 2026-12-19]).code
      assert_equal "A holiday can last up to 1 year. Pick an earlier last day.", refusal(holiday, to: %w[2026-12-19 9999-12-31]).message
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { Change.new(holiday, by: lisa, now: now, dates: [ nil, day("2026-12-26") ]).call }.code
      set(from: "2027-01-20", to: "2027-01-25")
      error = refusal(holiday, to: %w[2026-12-19 2027-01-20])
      assert_equal [ "holiday_overlaps", "Chloe already has a holiday in those dates." ], [ error.code, error.message ]

      christmas = t("2026-12-25 10:00")
      error = refusal(holiday, to: %w[2026-12-20 2027-01-09], at: christmas)
      assert_equal [ "invalid_date", "This holiday has started, so its first day stays. To start it on another day, remove it and set a new one." ],
                   [ error.code, error.message ]
      assert_equal [ day("2026-12-19"), day("2027-01-09") ], [ holiday.reload.starts_on, holiday.ends_on ]
      assert_equal "cancelled", jan_2.reload.status
      # Written when it was set, not on the day this test runs.
      holiday.update_columns(updated_at: set_at)
      assert_equal "holiday_over", refusal(holiday, at: t("2027-01-10 09:00")).code
    end

    test "the other parent removes it: Lisa still pays, and is told with Daniel" do
      tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
      ParentLinks.accept(ParentLinks.create(lisa, chloe, now: set_at), tom, now: set_at)
      holiday = set
      assert_equal holiday, StudentHolidays.find(tom, holiday.id)
      change(holiday, by: tom).call
      assert_equal [ "confirmed", lisa ], [ dec_19.reload.status, dec_19.payer ]
      assert_equal [ daniel, lisa ].sort_by(&:id), told.map(&:user).sort_by(&:id)
      note = told.find_by!(user: lisa)
      assert_equal [ "Tom Lee", %w[2026-12-19 2027-01-02 2027-01-09] ], note.data.values_at("changed_by_name", "back_dates")
    end

    test "only the student's own people find a holiday, also one a coach set" do
      holiday = set
      assert_equal holiday, StudentHolidays.find(lisa, holiday.id)
      assert_nil StudentHolidays.find(users(:alex), holiday.id)
      assert_nil StudentHolidays.find(lisa, "not-an-id")
      by_coach = StudentHoliday.create!(learner: chloe, coach_profile: coach, set_by: daniel, starts_on: day("2027-02-01"), ends_on: day("2027-02-07"))
      assert_equal by_coach, StudentHolidays.find(lisa, by_coach.id)
      assert_nil StudentHolidays.find(users(:alex), by_coach.id)
    end
  end
end
