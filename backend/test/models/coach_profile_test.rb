require "test_helper"

class CoachProfileTest < ActiveSupport::TestCase
  test "slug comes from the coach's name and gets a number when taken" do
    a = CoachProfile.create!(user: users(:daniel))
    b = CoachProfile.create!(user: users(:daniel_two)) # also named Daniel Reyes
    assert_equal "daniel-reyes", a.slug
    assert_equal "daniel-reyes-2", b.slug
  end

  test "slug is lowercase letters, digits and hyphens" do
    assert_not CoachProfile.new(user: users(:daniel), slug: "Daniel Reyes!").valid?
  end
end
