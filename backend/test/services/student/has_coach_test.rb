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
    assert_equal "No lessons yet", Student::Home.find_coach(tom)[:title]
  end

  # Buying from a coach's booking page (PackageLinks::Offered): picking a package makes a link nobody sent.
  test "a package link they made for themself on a coach's booking page is not having a coach until it is bought" do
    link = PackageLink.create!(coach_profile: daniel, package: Package.create!(**tennis, hours: 10, price_cents: 95_500),
                               payer: tom, from_booking_page: true)
    assert_not Student::HasCoach.call(tom)
    assert_equal "No lessons yet", Student::Home.find_coach(tom)[:title]

    Packages::Buy.new(link, tom, now: Time.current).call
    assert Student::HasCoach.call(tom)
  end

  test "a first booking with a coach: until a lesson, a request or a child's lesson with that coach, not another's" do
    assert_not Student::HasCoach.booked_with?(tom, daniel)
    lessons(:james_wu_request).update!(payer: tom)
    assert Student::HasCoach.booked_with?(tom, daniel), "it waits for Daniel"
    assert_not Student::HasCoach.booked_with?(tom, coach_profiles(:mei))
    lessons(:james_wu_request).update!(status: "declined")
    assert_not Student::HasCoach.booked_with?(tom, daniel), "nothing came of it"
    PackageLink.create!(coach_profile: daniel, package: Package.create!(**tennis, hours: 10, price_cents: 95_500), payer: tom)
    assert_not Student::HasCoach.booked_with?(tom, daniel), "a link sent is not a booking"
    GuardianLink.create!(parent: tom, learner: learners(:chloe))
    assert Student::HasCoach.booked_with?(tom, daniel), "the other parent booked"
  end

  {
    "a lesson they pay for" => proc { lessons(:chloe_today).update!(payer: tom) },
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
    "credit" => proc { give_credit(tom, 60) },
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
      assert_nil Student::Home.find_coach(tom)
    end
  end

  # Walked in a browser as someone new, 24 Dec 2026: the first coach asked didn't answer, and Home had nothing to press.
  {
    "a request the coach declined or didn't answer" => proc { lessons(:james_wong_cancelled).update!(payer: tom) },
    "a weekly request the coach declined" => proc { recurring_series(:chloe_saturdays).update!(payer: tom, status: "declined") },
    "a chat with a coach" => proc { Conversation.create!(coach_profile: daniel, person: tom) },
    "a place on a class's waiting list" => proc { GroupClassWait.create!(group_class: group_class, learner: learners(:chloe), payer: tom) }
  }.each do |what, make|
    test "#{what} is not having a coach yet: Home, with no coach's card, keeps Find a coach" do
      instance_exec(&make)
      travel_to t("2026-12-12 09:00") do
        home = Student::App::Home.new(tom, now: Time.current).call
        assert_empty home[:coaches]
        assert_equal [ "No lessons yet", "Find a coach" ], home[:find_coach]&.values_at(:title, :button)
      end
    end
  end

  test "a lesson that was booked and then cancelled leaves a coach, whose card is on Home" do
    travel_to t("2026-12-12 09:00") do
      request = create_request(learner: :chloe, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"), payer: tom)
      Requests::AcceptBooking.new(daniel, request, now: Time.current).call
      Lessons::CancelByStudent.new(tom, request.reload, scope: "this_lesson", now: Time.current).call
      home = Student::App::Home.new(tom, now: Time.current).call
      assert_equal [ [ "Daniel Reyes" ], nil ], [ home[:coaches].pluck(:name), home[:find_coach] ]
    end
  end

  def students_of(coach) = CoachStudent.create!(coach_profile: coach, payer: tom, learner: tom_junior, joined_on: Date.new(2026, 12, 1))

  def remove(coach)
    coach.user.update!(switched_off_at: t("2026-12-10 09:00"))
    coach.update!(removed_at: t("2026-12-10 09:00"))
  end

  # Seen in a browser, 23 Dec 2026: with their only coach removed, Home said "No lessons yet" and led nowhere.
  test "a coach who was removed, or closed their account, is no longer a coach: Home says so and offers Find a coach" do
    travel_to t("2026-12-12 09:00")
    lessons(:james_wong_cancelled).update!(payer: tom)
    says = { title: "Daniel is no longer on HiCoach", line: "Find a coach, or open another coach's link.", button: "Find a coach" }
    remove(daniel)
    assert_equal says, Student::Home.find_coach(tom)

    # Staff switch the account on again, and the coach is back (Admin::AccountSwitches).
    daniel.user.update!(switched_off_at: nil)
    daniel.update!(removed_at: nil)
    assert_equal "No lessons yet", Student::Home.find_coach(tom)[:title]
    students_of(daniel)
    assert_nil Student::Home.find_coach(tom)

    daniel.user.update!(closed_at: t("2026-12-11 09:00"))
    assert_equal says, Student::Home.find_coach(tom)
  end

  test "a coach whose account is only switched off can come back, and still counts" do
    students_of(daniel)
    daniel.user.update!(switched_off_at: t("2026-12-10 09:00"))
    assert_nil Student::Home.find_coach(tom)
  end

  test "with another coach still here, or credit or a lesson to come with the one who is gone, there is no Find a coach" do
    travel_to t("2026-12-12 09:00")
    students_of(daniel)
    remove(daniel)
    assert Student::Home.find_coach(tom)

    batch = give_credit(tom, 60)
    assert_nil Student::Home.find_coach(tom)
    batch.destroy!
    lessons(:chloe_dec_19).update!(payer: tom)
    assert_nil Student::Home.find_coach(tom)
    lessons(:chloe_dec_19).update!(status: "cancelled")
    assert Student::Home.find_coach(tom)

    students_of(coach_profiles(:mei))
    assert_nil Student::Home.find_coach(tom)
    remove(coach_profiles(:mei))
    assert_equal "Your coaches are no longer on HiCoach", Student::Home.find_coach(tom)[:title]
  end

  # A class's coach is the class's, so its places and waiting list are asked another way.
  test "a class of a coach who is gone doesn't count either" do
    GroupClassPlace.create!(group_class: group_class, learner: learners(:chloe), payer: tom)
    GroupClassWait.create!(group_class: group_class, learner: learners(:chloe), payer: tom)
    remove(daniel)
    assert_equal "Daniel is no longer on HiCoach", Student::Home.find_coach(tom)[:title]
  end

  test "a coach who is gone is named to someone who only stood on a class's waiting list" do
    GroupClassWait.create!(group_class: group_class, learner: learners(:chloe), payer: tom)
    remove(daniel)
    assert_equal "Daniel is no longer on HiCoach", Student::Home.find_coach(tom)[:title]
  end
end
