require "test_helper"

# What else the child has on at the times being booked (spec, "Student holidays" and "Parents and children"). Sat 12
# Dec 2026: Lisa and Tom are Chloe's parents; Chloe has lessons with Daniel, and with Mei.
module Student
  class OtherPlansTest < ActiveSupport::TestCase
    def daniel = coach_profiles(:daniel)
    def mei = coach_profiles(:mei)
    def lisa = users(:lisa)
    def chloe = learners(:chloe)
    def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])

    setup { [ lisa, tom ].each { GuardianLink.create!(parent: _1, learner: chloe) } }

    def line(*starts, user: lisa, learner: chloe, coach: daniel)
      OtherPlans.new(user, learner, coach, starts.map { [ t(_1), t(_1) + 1.hour ] }).line
    end

    def away(from, to, learner: chloe, coach: nil)
      StudentHoliday.create!(learner: learner, coach_profile: coach, set_by: lisa, starts_on: from, ends_on: to)
    end

    def with_mei(at, **more)
      create_confirmed(learner: :chloe, coach_profile: mei, payer: lisa, starts_at: t(at), ends_at: t(at) + 1.hour,
                       location_name: "Mei's court", **more)
    end

    test "a day the child is away says so, with the holiday's days" do
      away("2027-01-14", "2027-01-15")
      away("2027-01-30", "2027-02-02")
      away("2027-02-10", "2027-02-10")
      assert_nil line("2027-01-13 23:00")
      assert_equal "Chloe is away 14 to 15 Jan.", line("2027-01-14 00:00")
      assert_equal "Chloe is away 14 to 15 Jan.", line("2027-01-15 23:00", "2027-01-20 09:00")
      assert_nil line("2027-01-16 00:00")
      assert_equal "Chloe is away 14 to 15 Jan, 30 Jan to 2 Feb, and on 10 Feb.", line("2027-01-14 09:00", "2027-01-31 09:00", "2027-02-10 09:00")
    end

    test "a holiday one coach set counts with that coach only" do
      away("2027-01-14", "2027-01-15", coach: mei)
      assert_nil line("2027-01-14 09:00")
      assert_equal "Chloe is away 14 to 15 Jan.", line("2027-01-14 09:00", coach: mei)
    end

    test "a lesson, a class or an unanswered request with another coach at the same time is named, never its place or price" do
      with_mei("2027-01-14 16:30")
      with_mei("2027-01-15 09:00", status: "waiting_for_coach")
      group = GroupClass.create!(coach_profile: mei, sport: sports(:tennis), starts_at: t("2027-01-16 09:00"), ends_at: t("2027-01-16 10:00"),
                                 location_name: "Mei's court", capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      group.places.create!(learner: chloe, payer: tom, status: "confirmed")

      assert_equal "Chloe also has a lesson with Mei on Thu 14 Jan, 4:30 pm.", line("2027-01-14 17:00")
      assert_equal "Chloe also has a lesson with Mei on Thu 14 Jan, 4:30 pm.", line("2027-01-14 17:00", user: tom), "Lisa booked it, and Tom sees it"
      # One ends as the other starts.
      assert_nil line("2027-01-14 17:30", "2027-01-14 15:30")
      assert_equal "Chloe also has a lesson with Mei on Thu 14 Jan, 4:30 pm, a request to Mei for Fri 15 Jan, 9:00 am, and a class with Mei on Sat 16 Jan, 9:00 am.",
                   line("2027-01-16 09:30", "2027-01-15 09:30", "2027-01-14 16:30")

      Lesson.where(coach_profile: mei).update_all(status: "cancelled")
      assert_nil line("2027-01-14 17:00", "2027-01-15 09:00")
    end

    test "nobody reads it who doesn't act for the child, and a grown-up reads their own" do
      away("2027-01-14", "2027-01-15")
      with_mei("2027-01-14 16:30")
      assert_nil line("2027-01-14 16:30", user: nil)
      assert_nil line("2027-01-14 16:30", user: users(:marcus))
      assert_nil line("2027-01-14 16:30", learner: nil)
      # Lisa removes Tom, who paid for one of Chloe's lessons.
      with_mei("2027-01-20 16:30", payer: tom)
      GuardianLink.find_by!(parent: tom, learner: chloe).destroy!
      assert_nil line("2027-01-14 16:30", user: tom)

      away("2027-01-14", "2027-01-14", learner: learners(:marcus))
      create_confirmed(learner: :marcus, coach_profile: mei, starts_at: t("2027-01-14 09:00"), ends_at: t("2027-01-14 10:00"))
      assert_equal "You are away on 14 Jan. You also have a lesson with Mei on Thu 14 Jan, 9:00 am.",
                   line("2027-01-14 09:00", user: users(:marcus), learner: learners(:marcus))
    end

    test "a coach who books for themself reads what they teach then, also at their first booking; for their child they don't" do
      create_confirmed(learner: :marcus, coach_profile: daniel, starts_at: t("2027-01-14 09:00"), ends_at: t("2027-01-14 10:00"))
      group = GroupClass.create!(coach_profile: daniel, sport: sports(:tennis), starts_at: t("2027-01-16 09:00"), ends_at: t("2027-01-16 10:00"),
                                 location_name: "Kallang", capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      first = Learner.new(user: daniel.user, name: daniel.user.name)
      own = ->(*starts, learner: first) { line(*starts, user: daniel.user, learner: learner, coach: mei) }
      assert_equal "You also have a lesson with Marcus on Thu 14 Jan, 9:00 am and a class to teach on Sat 16 Jan, 9:00 am.",
                   own.("2027-01-14 09:30", "2027-01-16 08:30")
      assert_nil own.("2027-01-14 10:00", "2027-01-14 08:00")

      GuardianLink.create!(parent: daniel.user, learner: chloe)
      assert_nil own.("2027-01-14 09:30", learner: chloe)
      Lesson.where(coach_profile: daniel, starts_at: t("2027-01-14 09:00")).update_all(status: "cancelled")
      group.update!(status: "cancelled")
      assert_nil own.("2027-01-14 09:30", "2027-01-16 08:30")
    end
  end
end
