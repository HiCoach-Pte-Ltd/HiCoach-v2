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

  test "a login whose account was switched off or on can't be deleted: the record of who did it stays" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
    AccountSwitch.create!(user: tom, staff: users(:marcus), action: "switched_off", note: "Asked to be shut out", created_at: Time.current)

    assert_raises(ActiveRecord::DeleteRestrictionError) { tom.destroy }
    assert_equal [ true, 1 ], [ User.exists?(tom.id), AccountSwitch.where(user: tom).count ]
  end

  test "seen! records the time at most once an hour" do
    user = users(:lisa)
    user.seen!(t("2026-12-12 10:00"))
    assert_equal t("2026-12-12 10:00"), user.reload.last_seen_at
    user.seen!(t("2026-12-12 10:59"))
    assert_equal t("2026-12-12 10:00"), user.reload.last_seen_at
    user.seen!(t("2026-12-12 11:00"))
    assert_equal t("2026-12-12 11:00"), user.reload.last_seen_at
  end
end
