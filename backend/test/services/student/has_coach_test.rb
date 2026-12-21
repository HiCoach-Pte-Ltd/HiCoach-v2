require "test_helper"

# Who counts as having a coach (slice 11, gap choice 3), which decides whether the app's Home offers "Find a
# coach": Tom, a parent nobody invited, has none until any of these ties him to a coach.
class Student::HasCoachTest < ActiveSupport::TestCase
  def daniel = coach_profiles(:daniel)
  def tom = @tom ||= User.create!(email: "tom.ng@example.sg", name: "Tom Ng", roles: %w[student])
  def tom_junior = @tom_junior ||= Learner.create!(name: "Tom Ng Jr")
  def tennis = { coach_profile: daniel, sport: sports(:tennis) }

  def group_class
    GroupClass.create!(**tennis, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:30"),
                                 location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2,
                                 rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
  end

  test "someone with nothing, or only a child of their own with nothing, has no coach" do
    assert_not Student::HasCoach.call(tom)
    GuardianLink.create!(parent: tom, learner: tom_junior)
    assert_not Student::HasCoach.call(tom)
    assert Student::Home.find_coach?(tom)
  end

  # Buying from a coach's booking page (PackageLinks::Offered): picking a package makes a link nobody sent.
  test "a package link they made for themself on a coach's booking page is not having a coach until it is bought" do
    link = PackageLink.create!(coach_profile: daniel, package: Package.create!(**tennis, hours: 10, price_cents: 95_500),
                               payer: tom, from_booking_page: true)
    assert_not Student::HasCoach.call(tom)
    assert Student::Home.find_coach?(tom)

    Packages::Buy.new(link, tom, now: Time.current).call
    assert Student::HasCoach.call(tom)
  end

  {
    "a lesson they pay for" => proc { lessons(:chloe_today).update!(payer: tom) },
    "a lesson that was cancelled" => proc { lessons(:james_wong_cancelled).update!(payer: tom) },
    "a request waiting for the coach" => proc { lessons(:james_wu_request).update!(payer: tom) },
    "a child's lesson, booked by the other parent" => proc { GuardianLink.create!(parent: tom, learner: learners(:chloe)) },
    "a weekly lesson or weekly request" => proc { recurring_series(:chloe_saturdays).update!(payer: tom) },
    "a lesson link they claimed" => proc {
      LessonLink.create!(coach_profile: daniel, lesson: lessons(:alex_sun), claimed_by: tom, claimed_at: Time.current,
                         for_child: false, place_chosen_by: "coach")
    },
    "a package link sent to them" => proc {
      PackageLink.create!(coach_profile: daniel, package: Package.create!(**tennis, hours: 10, price_cents: 95_500), payer: tom)
    },
    "a package link they claimed" => proc {
      PackageLink.create!(coach_profile: daniel, package: Package.create!(**tennis, hours: 10, price_cents: 95_500),
                          claimed_by: tom, claimed_at: Time.current)
    },
    "a class place" => proc { GroupClassPlace.create!(group_class: group_class, learner: learners(:chloe), payer: tom) },
    "a place on a class's waiting list" => proc { GroupClassWait.create!(group_class: group_class, learner: learners(:chloe), payer: tom) },
    "credit" => proc { give_credit(tom, 60) },
    "a chat with a coach" => proc { Conversation.create!(coach_profile: daniel, person: tom) },
    "a row in the coach's Students" => proc {
      CoachStudent.create!(coach_profile: daniel, payer: tom, learner: learners(:chloe), joined_on: Date.new(2026, 12, 1))
    },
    "a child in the coach's Students, added with the other parent as payer" => proc {
      GuardianLink.create!(parent: tom, learner: tom_junior)
      CoachStudent.create!(coach_profile: daniel, payer: users(:lisa), learner: tom_junior, joined_on: Date.new(2026, 12, 1))
    }
  }.each do |what, make|
    test "#{what} is having a coach, and Home offers no Find a coach" do
      instance_exec(&make)
      assert Student::HasCoach.call(tom)
      assert_not Student::Home.find_coach?(tom)
    end
  end
end
