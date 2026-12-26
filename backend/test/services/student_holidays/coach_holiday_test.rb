require "test_helper"

module StudentHolidays
  # A coach sets a holiday for one student (spec, "A coach's holiday for one student", Joshua, 9 Dec
  # 2026). Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter Chloe's Saturday 11:00 am lessons
  # with Daniel (today, Sat 19 Dec and Sat 2 Jan are made; Sat 9 Jan isn't yet), and tells Daniel
  # that Chloe is away Sat 19 Dec to Sat 9 Jan.
  class CoachHolidayTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def daniel = users(:daniel)
    def lisa = users(:lisa)
    def chloe = learners(:chloe)
    def series = recurring_series(:chloe_saturdays)
    def dec_19 = lessons(:chloe_dec_19)
    def jan_2 = lessons(:chloe_jan_2)
    def day(text) = Date.iso8601(text)

    def plan(from: "2026-12-19", to: "2027-01-09")
      Plan.new(daniel, learners: [ chloe ], starts_on: day(from), ends_on: day(to), now: now, coach: coach)
    end

    def set(from: "2026-12-19", to: "2027-01-09", waive: false)
      Set.new(daniel, learners: [ chloe ], starts_on: day(from), ends_on: day(to), now: now, coach: coach, waive: waive).call.sole
    end

    def change(holiday, by:, to: nil) = Change.new(holiday, by: by, now: t("2026-12-13 10:00"), dates: to&.map { day(_1) })
    def told(kind = "student_holiday_set") = Notification.where(kind: kind)

    def with_mei
      create_confirmed(learner: :chloe, coach_profile: coach_profiles(:mei), payer: lisa,
                       starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
    end

    def tom
      @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: []).tap do
        ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), _1, now: now)
      end
    end

    test "it cancels only Chloe's lessons with Daniel, free before the window, and Lisa is told" do
      mei = with_mei
      holiday = set
      assert_equal [ coach, daniel ], [ holiday.coach_profile, holiday.set_by ]
      [ dec_19, jan_2 ].each do |lesson|
        c = lesson.reload.cancellation
        assert_equal [ "cancelled", "student_holiday", holiday, daniel, false ],
                     [ lesson.status, c.reason, c.student_holiday, c.cancelled_by, c.charged? ]
      end
      assert_equal "confirmed", mei.reload.status
      assert_equal %w[2026-12-19 2027-01-02 2027-01-09],
                   SeriesWeek.where(recurring_series: series, status: "skipped", reason: "student_holiday").order(:usual_starts_at)
                             .map { _1.usual_starts_at.in_time_zone.to_date.iso8601 }
      assert_equal 0, PenaltyPoint.count
      note = told.sole
      assert_equal [ lisa, "Daniel Reyes", false, 2, [ "2027-01-09" ] ],
                   [ note.user, *note.data.values_at("set_by_name", "waived"), note.data["lessons"].size, note.data["skipped_dates"] ]
      assert_equal 1, Notification.count
    end

    def body(user = lisa) = Push::Words.new(told.find_by!(user: user)).message.body

    test "the notice says nothing is charged, as Daniel's own holiday does, to both parents" do
      tom
      set
      [ lisa, tom ].each { assert_equal "Daniel set a holiday for Chloe, Sat 19 Dec – Sat 9 Jan. Cancelled Sat 19 Dec, Sat 2 Jan, and Sat 9 Jan. Nothing is charged.", body(_1) }
    end

    test "with a late cancellation in it, the notice doesn't say so, waived or not" do
      set(from: "2026-12-12", to: "2026-12-19")
      assert_match(/The lesson on Sat 12 Dec is a late cancellation, so it is charged\.\z/, body)
      assert_no_match(/Nothing is charged/, body)
    end

    test "a waived one comes back as credit, so nor does that" do
      set(from: "2026-12-12", to: "2026-12-19", waive: true)
      assert_match(/comes back as credit for booked or new lessons with Daniel\.\z/, body)
      assert_no_match(/Nothing is charged/, body)
    end

    test "a holiday that cancels nothing says nothing about money" do
      set(from: "2026-12-20", to: "2026-12-21")
      assert_equal "Daniel set a holiday, Sun 20 – Mon 21 Dec.", body
    end

    test "a class place in a month that is paid for isn't called free" do
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00"),
                                       location_name: "Bishan", capacity: 4, min_students: 1, rates: { "1" => 6000, "2" => 6000, "3" => 6000, "4" => 6000 })
      place = group_class.places.create!(learner: chloe, payer: lisa, status: "confirmed")
      { false => /Nothing is charged\.\z/, true => /Cancelled Tue 22 Dec\.\z/ }.each do |monthly, words|
        place.reload.update_columns(status: "confirmed", monthly: monthly)
        holiday = set(from: "2026-12-22", to: "2026-12-22")
        assert_match words, body
        assert_equal !monthly, body.include?("Nothing is charged")
        told.delete_all
        holiday.destroy!
      end
    end

    test "both of Chloe's parents are told" do
      tom
      set
      assert_equal [ lisa, tom ].sort_by(&:id), told.map(&:user).sort_by(&:id)
      assert_equal [ lisa, tom ].sort_by(&:id), StudentHolidays.told(chloe)
      assert_equal [ users(:alex) ], StudentHolidays.told(learners(:alex))
    end

    test "a parent whose account is switched off or closed isn't named as told" do
      review = -> { Coach::StudentHolidayReview.new(plan, now: now).told_line }
      tom
      assert_equal %w[Lisa Tom], review.call.scan(/Lisa|Tom/).sort
      %i[switched_off_at closed_at].each do |shut|
        tom.update_columns(shut => now)
        assert_equal "Lisa is told.", review.call
        assert_equal " Lisa has been told.", Coach::StudentHolidayChangeReview.have_been_told(StudentHolidays::Set.told_by_coach(plan))
        tom.update_columns(shut => nil)
      end
    end

    test "a lesson inside the window is charged unless Daniel waives it" do
      set(from: "2026-12-12", to: "2026-12-12")
      c = lessons(:chloe_today).reload.cancellation
      assert_equal [ true, nil ], [ c.charged?, c.waived_minutes ]
      assert_equal [ true ], told.sole.data["lessons"].map { _1["charged"] }
    end

    test "with the switch on, each late lesson is waived as the Waive button does" do
      set(from: "2026-12-12", to: "2026-12-12", waive: true)
      c = lessons(:chloe_today).reload.cancellation
      assert_equal [ true, 60, daniel, 60 ], [ c.charged?, c.waived_minutes, c.waived_by, c.credit_back_minutes ]
      assert_equal true, told.sole.data["waived"]
      assert_not Notification.exists?(kind: "cancellation_waived")
    end

    test "a booking that waits for Daniel is left for him to answer" do
      request = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-21 18:00"), ends_at: t("2026-12-21 19:00"))
      assert_empty plan.bookings
      set
      assert_equal "waiting_for_coach", request.reload.status
    end

    test "it can't share a day with another holiday that covers Daniel's lessons, but Lisa can set hers over it" do
      Set.new(lisa, learners: [ chloe ], starts_on: day("2027-01-01"), ends_on: day("2027-01-03"), now: now).call
      error = assert_raises(::Requests::Refused) { set }
      assert_equal [ "holiday_overlaps", "Chloe already has a holiday in those dates." ], [ error.code, error.message ]

      set(from: "2027-01-10", to: "2027-01-20")
      assert_raises(::Requests::Refused) { set(from: "2027-01-20", to: "2027-01-21") }
      assert_nothing_raised { Set.new(lisa, learners: [ chloe ], starts_on: day("2027-01-15"), ends_on: day("2027-01-16"), now: now).call }
    end

    test "a holiday another coach set is that coach's alone: it doesn't stop Daniel's, and neither sees the other's" do
      mei = coach_profiles(:mei)
      with_mei
      Set.new(mei.user, learners: [ chloe ], starts_on: day("2026-12-20"), ends_on: day("2026-12-31"), now: now, coach: mei).call
      assert_nothing_raised { set }
      assert_equal [ [ coach ], [ mei ] ], [ coach, mei ].map { |one| StudentHolidays.set_by_coach(one, now: now).map(&:coach_profile) }
    end

    test "Daniel removes it: the weeks come back, and Lisa is told, not Daniel" do
      holiday = set
      give_credit(lisa, 60)
      done = change(holiday, by: daniel).call
      assert_equal 3, done.back.size
      assert_equal [ "confirmed", "confirmed" ], [ dec_19.reload.status, jan_2.reload.status ]
      note = told("student_holiday_removed").sole
      assert_equal [ lisa, "Daniel Reyes" ], [ note.user, note.data["changed_by_name"] ]
      assert_match(/ Your 3 h of credit pays for them\.\z/, note.body)
    end

    test "Daniel shortens it, only his weeks are looked at" do
      with_mei
      holiday = set
      done = change(holiday, by: daniel, to: %w[2026-12-19 2026-12-26]).call
      assert_equal [ jan_2.starts_at, t("2027-01-09 11:00") ], done.back.map(&:starts_at)
      assert_equal [ lisa ], told("student_holiday_changed").map(&:user)
    end

    test "Lisa or Tom can remove it too, and Daniel is told even when nothing comes back" do
      holiday = set(from: "2027-03-01", to: "2027-03-02")
      assert_equal holiday, StudentHolidays.find(tom, holiday.id)
      done = change(holiday, by: tom).call
      assert_empty done.back
      assert_equal [ coach ], done.coaches
      assert_equal [ daniel ], told("student_holiday_removed").map(&:user)
      assert_not StudentHoliday.exists?(holiday.id)
    end
  end
end
