require "test_helper"

# Which sides of the app a login has: Daniel the coach, Lisa the parent, and someone new.
class Identity::SidesTest < ActiveSupport::TestCase
  def daniel = coach_profiles(:daniel)
  def wei_ling = @wei_ling ||= User.create!(email: "wei.ling@example.sg", name: "Wei Ling Tan", roles: [])
  def sides = Identity::Sides.of(wei_ling.reload)
  def tennis = { coach_profile: daniel, sport: sports(:tennis) }

  test "a coach, a parent and a student each have their own side; someone new has none" do
    assert_equal %w[coach], Identity::Sides.of(users(:daniel))
    assert_equal %w[student], Identity::Sides.of(users(:lisa))
    assert_equal %w[student], Identity::Sides.of(users(:priya))
    assert_equal [], sides
  end

  test "a coach who is also a parent has both, the coach side first" do
    GuardianLink.create!(parent: users(:daniel), learner: learners(:chloe))
    assert_equal %w[coach student], Identity::Sides.of(users(:daniel))
  end

  test "the coach role without a coach profile is not the coach side yet" do
    wei_ling.update!(roles: [ "coach" ])
    assert_equal [], sides
  end

  # None of these people has a role: someone who asked for a lesson on a booking page gets none.
  {
    "their own lessons" => proc { Learner.create!(name: "Wei Ling Tan", user: wei_ling) },
    "a child" => proc { GuardianLink.create!(parent: wei_ling, learner: learners(:chloe)) },
    "a lesson they pay for" => proc { lessons(:chloe_today).update!(payer: wei_ling) },
    "a weekly lesson they pay for" => proc { recurring_series(:chloe_saturdays).update!(payer: wei_ling) },
    "credit" => proc { give_credit(wei_ling, 60) },
    "a chat with a coach" => proc { Conversation.create!(coach_profile: daniel, person: wei_ling) },
    "a package link" => proc {
      package = Package.create!(**tennis, hours: 10, price_cents: 95_500)
      PackageLink.create!(coach_profile: daniel, package: package, payer: wei_ling)
    },
    "a class place" => proc {
      group_class = GroupClass.create!(**tennis, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:30"),
                                       location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2,
                                       rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      GroupClassPlace.create!(group_class: group_class, learner: learners(:chloe), payer: wei_ling)
    }
  }.each do |what, make|
    test "#{what} makes someone a student or parent" do
      instance_exec(&make)
      assert_equal %w[student], sides
      assert_equal [], wei_ling.roles
    end
  end
end
