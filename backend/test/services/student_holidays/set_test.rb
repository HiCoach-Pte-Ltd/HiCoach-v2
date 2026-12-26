require "test_helper"

module StudentHolidays
  # A student sets a holiday (spec, "Holiday periods" and "Student holidays", 9 Dec 2026). Sat 12 Dec
  # 2026, 8:45 am: Lisa pays for her daughter Chloe's Saturday 11:00 am lessons with Daniel. Lessons
  # are made for today, Sat 19 Dec and Sat 2 Jan; Sat 26 Dec is skipped for Daniel's own holiday, and
  # Sat 9 Jan isn't made yet.
  class SetTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def daniel = users(:daniel)
    def lisa = users(:lisa)
    def chloe = learners(:chloe)
    def series = recurring_series(:chloe_saturdays)
    def day(text) = Date.iso8601(text)

    # Lisa sets Chloe's holiday, Sat 19 Dec to Sat 9 Jan, unless told otherwise.
    def plan(user = lisa, who = [ chloe ], from: "2026-12-19", to: "2027-01-09")
      Plan.new(user, learners: who, starts_on: day(from), ends_on: day(to), now: now)
    end

    def set(user = lisa, who = [ chloe ], from: "2026-12-19", to: "2027-01-09")
      Set.new(user, learners: who, starts_on: day(from), ends_on: day(to), now: now).call
    end

    def refusal(*who, **dates) = assert_raises(::Requests::Refused) { set(*who, **dates) }
    def told = Notification.where(kind: "student_holiday_set")

    test "a login sets holidays for itself and its children" do
      assert_equal [ chloe ], StudentHolidays.people(lisa)
      assert_equal [ learners(:alex) ], StudentHolidays.people(users(:alex))
      own = Learner.create!(user: lisa, name: lisa.name)
      assert_equal [ own, chloe ], StudentHolidays.people(lisa)
    end

    test "the plan lists every lesson and week in the dates, and changes nothing" do
      p = plan
      assert_no_difference([ "StudentHoliday.count", "Cancellation.count", "SeriesWeek.count", "Notification.count" ]) do
        p.validate!
        assert_equal [ [ lessons(:chloe_dec_19), t("2026-12-19 11:00") ], [ lessons(:chloe_jan_2), t("2027-01-02 11:00") ],
                       [ nil, t("2027-01-09 11:00") ] ], p.items.map { [ _1.lesson, _1.starts_at ] }
        assert_equal [ false, false ], p.items.filter_map(&:decision).map(&:charged)
        assert_equal [ coach ], p.coaches
        assert_equal [ [ chloe, coach, day("2027-01-16") ] ], p.resumes.map { [ _1.learner, _1.coach, _1.date ] }
        assert_not p.empty?
      end
      assert plan(from: "2026-12-21", to: "2026-12-27").empty?
    end

    test "setting it cancels the lessons free, skips the weeks and frees Daniel's time" do
      holiday = set.sole
      assert_equal [ chloe, lisa, nil, day("2026-12-19"), day("2027-01-09") ],
                   [ holiday.learner, holiday.set_by, holiday.coach_profile, holiday.starts_on, holiday.ends_on ]
      %i[chloe_dec_19 chloe_jan_2].each do |name|
        lesson = lessons(name).reload
        c = lesson.cancellation
        assert_equal [ "cancelled", "student_holiday", holiday, lisa, false, false ],
                     [ lesson.status, c.reason, c.student_holiday, c.cancelled_by, c.inside_window, c.charged? ]
      end
      assert_equal "confirmed", lessons(:chloe_today).reload.status
      skipped = SeriesWeek.where(recurring_series: series, status: "skipped", reason: "student_holiday").order(:usual_starts_at)
      assert_equal %w[2026-12-19 2027-01-02 2027-01-09], skipped.map { _1.usual_starts_at.in_time_zone.to_date.iso8601 }
      assert_equal 0, PenaltyPoint.count
      # Daniel's Saturday 11:00 am is free in the holiday, and held again after it.
      assert_nil Series::Holds.holder(coach, t("2027-01-09 11:00"), t("2027-01-09 12:00"))
      assert_equal series, Series::Holds.holder(coach, t("2027-01-16 11:00"), t("2027-01-16 12:00"))
      assert_equal "active", series.reload.status
      assert_equal [ holiday ], StudentHolidays.upcoming(lisa, now: now)
    end

    test "Daniel is told once, with the lessons and the weeks; nobody gets a skipped-week notice" do
      set
      note = told.sole
      assert_equal daniel, note.user
      assert_equal({ "starts_on" => "2026-12-19", "ends_on" => "2027-01-09", "set_by_name" => "Lisa Moh", "learner_names" => [ "Chloe" ],
                     "lessons" => [
                       { "id" => lessons(:chloe_dec_19).id, "starts_at" => "2026-12-19T11:00:00+08:00", "ends_at" => "2026-12-19T12:00:00+08:00", "learner_name" => "Chloe", "charged" => false },
                       { "id" => lessons(:chloe_jan_2).id, "starts_at" => "2027-01-02T11:00:00+08:00", "ends_at" => "2027-01-02T12:00:00+08:00", "learner_name" => "Chloe", "charged" => false }
                     ],
                     "skipped_dates" => [ "2027-01-09" ], "classes" => [], "to_coach" => true }, note.data)
      assert_not Notification.exists?(kind: "week_skipped")
    end

    test "with lessons with two coaches, each coach is told only of their own" do
      mei = create_confirmed(learner: :chloe, coach_profile: coach_profiles(:mei), payer: lisa,
                             starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      set
      assert_equal "cancelled", mei.reload.status
      starts = ->(user) { told.find_by!(user: user).data["lessons"].map { _1["starts_at"] } }
      assert_equal %w[2026-12-19T11:00:00+08:00 2027-01-02T11:00:00+08:00], starts.(daniel)
      assert_equal %w[2026-12-20T09:00:00+08:00], starts.(coach_profiles(:mei).user)
      assert_empty told.find_by!(user: coach_profiles(:mei).user).data["skipped_dates"]
    end

    test "a lesson inside the coach's cancellation window is still charged, with no penalty point" do
      set(from: "2026-12-12", to: "2026-12-13")
      c = lessons(:chloe_today).reload.cancellation
      assert_equal [ "student_holiday", true, true, true ], [ c.reason, c.inside_window, c.charged?, c.late? ]
      assert_equal 0, PenaltyPoint.count
      assert_equal [ true ], told.sole.data["lessons"].map { _1["charged"] }
    end

    test "a late lesson a promo code paid for in full isn't said to be charged; one its credit pays for is" do
      code = PromoCode.create!(code: "FREE2", coach_profile: coach, percent_off: 100)
      lessons(:chloe_today).update!(rate_cents: 8000, reserved_credit_minutes: 0, promo_code: code)
      set(from: "2026-12-12", to: "2026-12-13")
      assert_equal "Lisa set a holiday for Chloe, Sat 12 – Sun 13 Dec. Cancelled Sat 12 Dec. " \
                   "The lesson on Sat 12 Dec is a late cancellation. FREE2 took off the whole price, so nothing is charged.", Push::Words.for(told.sole).body
      assert_nil Lessons::Payment.new(lessons(:chloe_today).tap { _1.reserved_credit_minutes = 60 }, now: now).late_free_code
    end

    test "no lesson is made in the holiday afterwards, and the weekly lesson carries on after it" do
      set
      made = Series::Extend.new(series, now: t("2026-12-20 03:17")).call
      assert_equal [ t("2027-01-16 11:00") ], made.map(&:starts_at)
    end

    test "a one-off lesson is cancelled too, and its waiting request lapses" do
      alex = users(:alex)
      set(alex, [ learners(:alex) ], from: "2026-12-13", to: "2026-12-13")
      lesson = lessons(:alex_next_sunday).reload
      assert_equal [ "cancelled", "student_holiday", alex, false ],
                   [ lesson.status, lesson.cancellation.reason, lesson.cancellation.cancelled_by, lesson.cancellation.charged? ]
      assert_not_equal "waiting", reschedule_requests(:alex_moves_sunday).reload.status
      error = refusal(alex, [ learners(:alex) ], from: "2026-12-13", to: "2026-12-14")
      assert_equal [ "holiday_overlaps", "You already have a holiday in those dates." ], [ error.code, error.message ]
    end

    test "a booking in the dates that waits for the coach is taken back" do
      marcus = users(:marcus)
      booking = create_request(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      assert_equal [ booking ], plan(marcus, [ learners(:marcus) ], from: "2026-12-20", to: "2026-12-21").bookings
      set(marcus, [ learners(:marcus) ], from: "2026-12-20", to: "2026-12-21")
      assert_equal [ "cancelled", "request_withdrawn" ], [ booking.reload.status, booking.cancellation.reason ]
      assert_not_includes Coach::Requests.waiting_bookings(coach), booking
    end

    test "a booking in the dates that somebody else pays for is left for them" do
      mine, theirs = [ users(:marcus), users(:priya) ].map.with_index do |payer, i|
        create_request(learner: :marcus, payer: payer, starts_at: t("2026-12-21 13:00") + i.days, ends_at: t("2026-12-21 14:00") + i.days)
      end
      set(users(:marcus), [ learners(:marcus) ])
      assert_equal %w[cancelled waiting_for_coach], [ mine, theirs ].map { _1.reload.status }
    end

    test "dates that can't be a holiday, nobody ticked and a second holiday over the same days are refused" do
      assert_equal "invalid_date", refusal(from: "2026-12-11", to: "2026-12-20").code
      assert_equal "invalid_date", refusal(from: "2026-12-20", to: "2026-12-19").code
      assert_equal "A holiday can last up to 1 year. Pick an earlier last day.", refusal(from: "2026-12-20", to: "2027-12-21").message
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { Set.new(lisa, learners: [ chloe ], starts_on: nil, ends_on: day("2026-12-20"), now: now).call }.code
      error = refusal(lisa, [])
      assert_equal [ "holiday_nobody", "Tick who is away." ], [ error.code, error.message ]
      assert_equal 0, StudentHoliday.count

      set
      error = refusal(from: "2027-01-09", to: "2027-01-20")
      assert_equal [ "holiday_overlaps", "Chloe already has a holiday in those dates." ], [ error.code, error.message ]
      assert_equal 1, StudentHoliday.count
      assert_equal 1, set(from: "2027-01-10", to: "2027-01-20").size
    end

    # The second of two identical requests at once: its first check ran before the first holiday was saved,
    # so only the check inside the lock can see it.
    def checked_before_the_first_was_saved(&)
      real = Plan.method(:new)
      built = 0
      first_check_passes = lambda do |*args, **options|
        real.call(*args, **options).tap { |plan| plan.define_singleton_method(:validate!) { nil } if (built += 1) == 1 }
      end
      Plan.stub(:new, first_check_passes, &)
    end

    test "the same holiday set twice at once is refused the second time, with lessons in the dates or none" do
      # Nothing is booked from Mon 11 to Fri 15 Jan, so there is no coach to lock.
      assert_empty plan(from: "2027-01-11", to: "2027-01-15").coaches
      [ %w[2026-12-19 2027-01-09], %w[2027-01-11 2027-01-15] ].each do |from, to|
        set(from: from, to: to)
        assert_no_difference([ "StudentHoliday.count", "Cancellation.count", "SeriesWeek.count", "Notification.count" ]) do
          error = checked_before_the_first_was_saved { refusal(from: from, to: to) }
          assert_equal [ "holiday_overlaps", "Chloe already has a holiday in those dates." ], [ error.code, error.message ]
        end
      end
    end

    test "the other parent sets Chloe's holiday: Lisa still pays, and is told with Daniel" do
      tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
      ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), tom, now: now)
      assert_equal [ chloe ], StudentHolidays.people(tom)
      set(tom)
      lesson = lessons(:chloe_dec_19).reload
      assert_equal [ "cancelled", lisa, tom ], [ lesson.status, lesson.payer, lesson.cancellation.cancelled_by ]
      assert_equal [ daniel, lisa ].sort_by(&:id), told.map(&:user).sort_by(&:id)
      note = told.find_by!(user: lisa)
      assert_equal [ "Tom Lee", [ "Chloe" ], 2 ], [ note.data["set_by_name"], note.data["learner_names"], note.data["lessons"].size ]
    end
  end
end
