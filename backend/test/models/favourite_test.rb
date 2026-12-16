require "test_helper"

# A favourite is one row for each login and coach: the database refuses a second, whoever writes it.
class FavouriteTest < ActiveSupport::TestCase
  test "one favourite for each login and coach" do
    Favourite.create!(user: users(:lisa), coach_profile: coach_profiles(:daniel))
    assert_raises(ActiveRecord::RecordNotUnique) { Favourite.create!(user: users(:lisa), coach_profile: coach_profiles(:daniel)) }
    assert Favourite.create!(user: users(:marcus), coach_profile: coach_profiles(:daniel))
  end

  test "a favourite goes when its login or coach is deleted" do
    coach = CoachProfile.create!(user: User.create!(name: "Ada Low", email: "ada-low@example.sg", roles: %w[coach]))
    Favourite.create!(user: users(:lisa), coach_profile: coach)
    coach.destroy!
    assert_empty Favourite.all
  end
end
