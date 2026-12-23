require "test_helper"

# Who "Who is it for?" starts at (spec, "Simpler booking screens"): the first of the people.
module Student
  class BookingPagePeopleTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def lisa = users(:lisa)
    def names(coach = :daniel) = BookingPage.new(coach_profiles(coach), lisa, now: now).people.map(&:last)

    def lesson(coach, learner)
      Lesson.create!(coach_profile: coach_profiles(coach), sport: sports(:tennis), learner: learner, payer: lisa, status: "confirmed",
                     starts_at: t("2027-01-06 10:00"), ends_at: t("2027-01-06 11:00"), created_via: "student_booking",
                     rate_cents: 8000, cancellation_window_hours: 24)
    end

    setup do
      @own = lisa.learners.first || Learner.create!(name: lisa.name, user: lisa)
    end

    test "a parent whose lessons are all a child's starts at that child" do
      assert_equal [ "Chloe", "Me", "A new child" ], names
    end

    test "someone whose own lesson was the last starts at Me" do
      lesson(:daniel, @own)
      assert_equal [ "Me", "Chloe", "A new child" ], names
    end

    test "with another coach, that coach's last lesson decides before a later one elsewhere" do
      lesson(:mei, @own)
      assert_equal "Me", names(:mei).first
      assert_equal "Chloe", names.first
    end

    test "with no lessons at all, and signed out, it starts at Me" do
      Lesson.where(learner: learners(:chloe)).update_all(learner_id: learners(:marcus).id)
      assert_equal "Me", names.first
      assert_equal [ "Me", "A new child" ], BookingPage.new(coach_profiles(:daniel), nil, now: now).people.map(&:last)
    end
  end
end
