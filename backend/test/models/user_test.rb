require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "one login can hold several roles" do
    u = users(:daniel)
    u.update!(roles: %w[coach parent])
    assert u.has_role?("coach")
    assert u.has_role?("parent")
  end

  test "roles outside the four are refused" do
    assert_not User.new(email: "a@b.sg", name: "A", roles: %w[superuser]).valid?
  end

  test "a login without a password is valid (Google and Apple sign-in)" do
    assert User.new(email: "a@b.sg", name: "A", roles: %w[student], google_uid: "g-1").valid?
  end
end
