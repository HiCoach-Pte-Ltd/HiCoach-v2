require "test_helper"

module StudentHolidays
  # A holiday and group classes (Joshua, 9 Dec 2026): the places in classes inside the holiday are
  # given up, and a member of a weekly class keeps the weeks after it. Sat 12 Dec 2026, 8:45 am:
  # Chloe is in Daniel's Wednesday 8:00 am class, which has weeks on 16, 23 and 30 Dec and 6 Jan.
  class ClassPlacesTest < ActiveSupport::TestCase
    setup do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, repeats: true, location_name: "Kallang Tennis Centre",
                 capacity: 4, min_students: 2, title: "Beginners' clinic",
                 rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                          { students: 4, hourly_rate_cents: 5500 } ] }
      first = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
      @weekly = first.group_class_series
      GroupClasses::Join.new(first, lisa, now: now, child_names: [ "Chloe" ]).call
    end

    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def lisa = users(:lisa)
    def chloe = learners(:chloe)

    def set(from, to) = Set.new(lisa, learners: [ chloe ], starts_on: Date.iso8601(from), ends_on: Date.iso8601(to), now: now).call
    def places = GroupClassPlace.where(learner: chloe).joins(:group_class).order("group_classes.starts_at")

    test "the places in the holiday are given up, and Chloe keeps the other weeks" do
      assert_equal %w[confirmed confirmed confirmed confirmed], places.map(&:status)
      set("2026-12-21", "2027-01-01")
      assert_equal %w[confirmed cancelled cancelled confirmed], places.map(&:status)
      assert @weekly.members.confirmed.exists?(learner: chloe)
      note = Notification.find_by!(user: users(:daniel), kind: "student_holiday_set")
      assert_equal [ [ "Beginners' clinic", "2026-12-23T08:00:00+08:00", "Chloe" ], [ "Beginners' clinic", "2026-12-30T08:00:00+08:00", "Chloe" ] ],
                   note.data["classes"].map { _1.values_at("title", "starts_at", "learner_name") }
      assert_equal [ [ "Chloe" ], [], [] ], note.data.values_at("learner_names", "lessons", "skipped_dates")
    end

    test "with classes with two coaches, each coach is told only of their own" do
      mei = coach_profiles(:mei)
      hers = GroupClass.create!(coach_profile: mei, sport: sports(:tennis), starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00"),
                                location_name: "Bishan", capacity: 4, min_students: 1, rates: { "1" => 6000, "2" => 6000, "3" => 6000, "4" => 6000 })
      hers.places.create!(learner: chloe, payer: lisa, status: "confirmed")
      set("2026-12-21", "2026-12-24")
      starts = ->(user) { Notification.find_by!(user: user, kind: "student_holiday_set").data["classes"].map { _1["starts_at"] } }
      assert_equal %w[2026-12-23T08:00:00+08:00], starts.(users(:daniel))
      assert_equal %w[2026-12-22T10:00:00+08:00], starts.(mei.user)
    end

    test "a week made later inside a holiday has no place for Chloe; the week after it does" do
      set("2027-01-11", "2027-01-17")
      made = GroupClasses::ExtendWeekly.new(@weekly, now: t("2026-12-20 03:17")).call
      assert_equal [ t("2027-01-13 08:00") ], made.map(&:starts_at)
      assert_empty made.first.places
      later = GroupClasses::ExtendWeekly.new(@weekly, now: t("2026-12-27 03:17")).call
      assert_equal [ t("2027-01-20 08:00") ], later.map(&:starts_at)
      assert_equal [ chloe ], later.first.places.confirmed.map(&:learner)
    end

    test "joining gives no place in a later week Chloe is away for, and says so first" do
      first = @weekly.group_classes.order(:starts_at).first
      GroupClasses::Leave.new(first, lisa, learner_id: chloe.id, scope: "every_week", now: now).call
      StudentHoliday.create!(learner: chloe, set_by: lisa, starts_on: "2026-12-21", ends_on: "2027-01-01")
      page = GroupClasses::Page.new(first.reload, lisa, now: now)
      assert_equal "Joining gives you a place in the class every week. Chloe is away on Wed 23 Dec and Wed 30 Dec, so Chloe gets no place on those days.",
                   page.weekly_line

      join = -> { GroupClasses::Join.new(first.reload, lisa, now: now, child_names: [ "Chloe" ]).call }
      join.call
      assert_equal [ t("2026-12-16 08:00"), t("2027-01-06 08:00") ], places.confirmed.map { _1.group_class.starts_at }

      GroupClasses::Leave.new(first, lisa, learner_id: chloe.id, scope: "this_class", now: now).call
      join.call
      assert_equal 2, places.confirmed.count, "coming back to this week brings no week of the holiday either"
    end

    test "the week on the page is joined, also when they are away then, and removing the holiday gives the other weeks" do
      holiday = StudentHoliday.create!(learner: learners(:marcus), set_by: users(:marcus), starts_on: "2026-12-16", ends_on: "2026-12-23")
      first = @weekly.group_classes.order(:starts_at).first
      assert_equal "Joining gives you a place in the class every week. You're away on Wed 16 Dec. If you join, you still get the place in that class. " \
                   "You're away on Wed 23 Dec, so you get no place that day.", GroupClasses::Page.new(first, users(:marcus), now: now).weekly_line
      GroupClasses::Join.new(first, users(:marcus), now: now, myself: true).call
      assert_equal [ t("2026-12-16 08:00"), t("2026-12-30 08:00"), t("2027-01-06 08:00") ],
                   GroupClassPlace.confirmed.where(learner: learners(:marcus)).map { _1.group_class.starts_at }.sort

      Change.new(holiday, by: users(:marcus), now: now).call
      assert_equal 4, GroupClassPlace.confirmed.where(learner: learners(:marcus)).count
    end

    test "a one-off class says too when someone who can join is away that day" do
      one_off = GroupClasses::Create.new(coach, ActionController::Parameters.new(
        starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2,
        rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ]
      ), now: now).call
      line = ->(user) { GroupClasses::Page.new(one_off.reload, user, now: now).weekly_line }
      assert_nil line.(lisa)
      set("2026-12-17", "2026-12-17")
      assert_equal "Chloe is away on Thu 17 Dec. If Chloe joins, Chloe still gets the place in that class.", line.(lisa)
      assert_nil line.(users(:marcus))
      assert_nil line.(nil)
    end

    test "a holiday the coach set for them counts the same with that coach, and the coach's own leaves no class to join" do
      holiday = Set.new(coach.user, learners: [ learners(:marcus) ], starts_on: Date.new(2026, 12, 23), ends_on: Date.new(2026, 12, 23), now: now, coach: coach).call.sole
      ::Holidays::Set.new(coach, starts_on: Date.new(2026, 12, 30), ends_on: Date.new(2026, 12, 30), now: now).call
      weeks = -> { GroupClassPlace.confirmed.where(learner: learners(:marcus)).map { _1.group_class.starts_at }.sort }
      GroupClasses::Join.new(@weekly.group_classes.order(:starts_at).first, users(:marcus), now: now, myself: true).call
      assert_equal [ t("2026-12-16 08:00"), t("2027-01-06 08:00") ], weeks.()

      Change.new(holiday, by: coach.user, now: now).call
      assert_equal [ t("2026-12-16 08:00"), t("2026-12-23 08:00"), t("2027-01-06 08:00") ], weeks.()
    end
  end
end
