require "test_helper"

module StudentHolidays
  # Removing a holiday and group classes (spec, "Details of removing or changing a student
  # holiday"). Sat 12 Dec 2026, 8:45 am: Chloe is in Daniel's Wednesday 8:00 am class, which has
  # weeks on 16, 23 and 30 Dec and 6 Jan. Her holiday, Mon 21 Dec to Fri 1 Jan, gave up her places
  # on 23 and 30 Dec.
  class ChangeClassPlacesTest < ActiveSupport::TestCase
    setup do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      @weekly = GroupClasses::Create.new(coach, ActionController::Parameters.new(class_params.merge(repeats: true)), now: set_at)
                                    .call.group_class_series
      GroupClasses::Join.new(@weekly.group_classes.order(:starts_at).first, lisa, now: set_at, child_names: [ "Chloe" ]).call
    end

    def class_params
      { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre",
        capacity: 4, min_students: 2, title: "Beginners' clinic",
        rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                 { students: 4, hourly_rate_cents: 5500 } ] }
    end

    def set_at = t("2026-12-12 08:45")
    def now = t("2026-12-13 10:00")
    def coach = coach_profiles(:daniel)
    def lisa = users(:lisa)
    def chloe = learners(:chloe)
    def day(text) = Date.iso8601(text)

    def set(from, to) = Set.new(lisa, learners: [ chloe ], starts_on: day(from), ends_on: day(to), now: set_at).call.sole
    def remove(holiday, at: now) = Change.new(holiday, by: lisa, now: at).call
    def places = GroupClassPlace.where(learner: chloe).joins(:group_class).order("group_classes.starts_at")
    def week(text) = @weekly.group_classes.find_by!(starts_at: t(text))

    test "the review says a place given up costs nothing, and when her weekly class starts again" do
      review = ->(plan_coach) do
        plan = Plan.new(lisa, learners: [ chloe ], starts_on: day("2026-12-21"), ends_on: day("2027-01-01"), now: set_at, coach: plan_coach)
        plan_coach ? Coach::StudentHolidayReview.new(plan, now: set_at) : Student::HolidayReview.new(plan, lisa, now: set_at)
      end
      details = review.(nil).lines.select { _1.title.start_with?("Beginners' clinic") }.map(&:detail)
      assert_equal [ "Chloe's place is given up. Nothing is charged." ] * 2, details
      assert_includes review.(nil).resume_lines, "Chloe's weekly class with Daniel starts again on Wed 6 Jan."
      assert_includes review.(coach).resume_lines, "Chloe's weekly class starts again on Wed 6 Jan."

      # The last week made is in the holiday: no later week is booked yet, so nothing is promised.
      long = Plan.new(lisa, learners: [ chloe ], starts_on: day("2026-12-21"), ends_on: day("2027-01-08"), now: set_at)
      assert_empty long.class_resumes
    end

    test "the weeks of her weekly class come back, and Daniel is told" do
      holiday = set("2026-12-21", "2027-01-01")
      assert_equal %w[confirmed cancelled cancelled confirmed], places.map(&:status)
      done = remove(holiday)
      assert_equal %w[confirmed confirmed confirmed confirmed], places.map(&:status)
      assert_equal [ nil ], places.map(&:cancelled_at).uniq
      assert_equal 2, done.class_back.size
      note = Notification.find_by!(user: users(:daniel), kind: "student_holiday_removed")
      assert_equal [ [ "Beginners' clinic", "2026-12-23T08:00:00+08:00", "Chloe" ], [ "Beginners' clinic", "2026-12-30T08:00:00+08:00", "Chloe" ] ],
                   note.data["back_classes"].map { _1.values_at("title", "starts_at", "learner_name") }
      assert_equal [], note.data["back_dates"]
    end

    test "a week that has filled up meanwhile, and one less than 24 hours away, stay given up" do
      holiday = set("2026-12-21", "2027-01-01")
      full = week("2026-12-30 08:00")
      full.update_columns(capacity: 2)
      full.places.create!(learner: learners(:alex), payer: users(:alex), status: "confirmed")
      full.places.create!(learner: learners(:marcus), payer: users(:marcus), status: "confirmed")
      done = remove(holiday, at: t("2026-12-22 09:00"))
      assert_equal [ [ t("2026-12-23 08:00"), "soon" ], [ t("2026-12-30 08:00"), "full" ] ],
                   done.class_staying.map { [ _1.group_class.starts_at, _1.why ] }
      assert_empty done.class_back
      assert_equal %w[confirmed cancelled cancelled confirmed], places.map(&:status)
      assert_not Notification.exists?(kind: "student_holiday_removed")
    end

    # Daniel's classes are free to cancel until 48 hours before. On Mon 14 Dec at 10:00 am that has passed for Wed 16 Dec,
    # which is still more than 24 hours away.
    test "a place taken again during the holiday and then given up late stays given up: it was charged" do
      with_payments do
        give_card(lisa)
        @weekly.group_classes.each { _1.update!(cancellation_window_hours: 48, cancellation_night_before_minute: nil) }
        wednesday = week("2026-12-16 08:00")
        %i[alex marcus].each { wednesday.places.create!(learner: learners(_1), payer: users(_1), status: "confirmed") }
        holiday = set("2026-12-16", "2026-12-24")
        GroupClasses::Join.new(wednesday.reload, lisa, now: now, child_names: [ "Chloe" ]).call
        left = t("2026-12-14 10:00")
        GroupClasses::Leave.new(wednesday.reload, lisa, learner_id: chloe.id, scope: "this_class", now: left).call
        charge = places.first.late_charge_cents
        assert_operator charge.to_i, :>, 0

        review = Student::HolidayChangeReview.new(Change.new(holiday, by: lisa, now: left + 1.hour).preview, lisa, now: left + 1.hour)
        assert_includes review.lines.map(&:detail), "Chloe's place stays given up: #{Student::HolidayChangeReview::WHY.fetch('charged')} You still pay #{Copy.money(charge)} for it."
        assert_equal [ t("2026-12-23 08:00") ], remove(holiday, at: left + 1.hour).class_back.map { _1.group_class.starts_at }
        assert_equal [ "cancelled", charge ], places.first.then { [ _1.status, _1.late_charge_cents ] }
      end
    end

    test "a week made during the holiday, which gave her no place, gets one" do
      holiday = set("2027-01-11", "2027-01-17")
      made = GroupClasses::ExtendWeekly.new(@weekly, now: t("2026-12-20 03:17")).call.sole
      assert_empty made.places
      remove(holiday, at: t("2026-12-20 09:00"))
      assert_equal [ [ chloe, lisa, "confirmed" ] ], made.places.reload.map { [ _1.learner, _1.payer, _1.status ] }
    end

    test "a week she cancelled herself before the holiday stays cancelled" do
      mine = places.find { _1.group_class.starts_at == t("2026-12-23 08:00") }
      mine.update!(status: "cancelled", cancelled_at: t("2026-12-11 20:00"))
      done = remove(set("2026-12-21", "2027-01-01"))
      assert_equal [ t("2026-12-30 08:00") ], done.class_back.map { _1.group_class.starts_at }
      assert_equal %w[confirmed cancelled confirmed confirmed], places.map(&:status)
    end

    test "a place in a one-off class stays given up: she joins again" do
      one_off = GroupClasses::Create.new(coach, ActionController::Parameters.new(class_params.merge(starts_at: "2026-12-22T15:00:00+08:00")),
                                         now: set_at).call
      GroupClasses::Join.new(one_off, lisa, now: set_at, child_names: [ "Chloe" ]).call
      holiday = set("2026-12-22", "2026-12-22")
      done = remove(holiday)
      assert_equal [ one_off ], done.places_to_rejoin.map(&:group_class)
      assert_empty done.class_back
      assert_equal "cancelled", one_off.places.find_by!(learner: chloe).status
    end
  end
end
