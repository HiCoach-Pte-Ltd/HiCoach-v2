require "test_helper"
require_relative "admin_test_helper"

# Staff correct a person's name from their page, with a reason and a record of who did it (Admin::Names; P23).
class AdminNamesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  test "signed out, nothing is changed" do
    save(users(:lisa), "Someone Else")
    assert_redirected_to admin_sign_in_path
    assert_equal "Lisa Moh", users(:lisa).reload.name
  end

  test "staff correct Lisa's name: her page says the name before, the reason and who did it; Chloe's name stays" do
    own = Learner.create!(user: users(:lisa), name: "Lisa Moh")
    sign_in_staff
    get admin_student_path(users(:lisa))
    assert_select "#name input[name=name][value='Lisa Moh']"

    save(users(:lisa), "  Lisa   Mok ")
    assert_redirected_to admin_student_path(users(:lisa), anchor: "account")
    assert_equal "Lisa Moh is now Lisa Mok.", flash[:notice]
    assert_equal [ "Lisa Mok", "Lisa Mok", "Chloe" ], [ users(:lisa).reload.name, own.reload.name, learners(:chloe).reload.name ]
    follow_redirect!
    assert_select "#account li", /Name corrected by Sam Staff.*"Lisa Moh" became "Lisa Mok"\. Asked by email/m
  end

  test "a second press, no reason, an empty name and a closed account change nothing and say why" do
    sign_in_staff
    { [ "Lisa Moh", "Asked by email" ] => "The name is already Lisa Moh.", [ "Lisa Mok", " " ] => "Write why Lisa Moh's name is changed.",
      [ " ", "Asked by email" ] => User::NAME_ASK }.each do |(name, reason), said|
      save(users(:lisa), name, reason)
      assert_equal said, flash[:alert]
    end
    users(:lisa).update!(closed_at: Time.current)
    save(users(:lisa), "Lisa Mok")
    assert_equal "Lisa Moh's account is closed, so its name can't be changed.", flash[:alert]
    get admin_student_path(users(:lisa))
    assert_select "#name", 0
    assert_equal [ "Lisa Moh", 0 ], [ users(:lisa).reload.name, AccountSwitch.count ]
  end

  test "a coach's booking link stays" do
    coach = coach_profiles(:daniel)
    sign_in_staff
    assert_no_changes(-> { coach.reload.slug }) { save(coach.user, "Dan Reyes") }
    assert_redirected_to admin_coach_path(coach, anchor: "account")
    assert_equal "Dan Reyes", coach.user.reload.name
  end

  private

  def save(user, name, reason = "Asked by email") = post(name_admin_account_switch_path(user), params: { name: name, reason: reason })
end
