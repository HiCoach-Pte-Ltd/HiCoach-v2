require "test_helper"
require_relative "admin_test_helper"

# Staff take a parent off a child from the parent's page (Admin::ParentRemovals; P53).
class AdminParentRemovalsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])

  def co_parent
    GuardianLink.find_or_create_by!(parent: lisa, learner: chloe)
    GuardianLink.find_or_create_by!(parent: tom, learner: chloe)
  end

  test "staff see each other parent with a remove form, and removing one tells them" do
    co_parent
    sign_in_staff
    get admin_student_path(lisa)
    assert_select "#people form input[name=parent_id][value=?]", tom.id
    remove = admin_account_child_parent_removal_path(lisa, chloe)
    assert_equal "Remove Tom Lee as a parent of Chloe? Only the parent link goes: lessons they booked stay theirs, and Tom Lee is told.",
                 css_select("form[action='#{remove}']").sole["data-ask"]
    # Refused, the page names the form and the box to put right.
    post remove, params: { parent_id: tom.id, reason: " " }
    follow_redirect!
    assert_select "[data-refused][data-form='#{remove} '][data-field=reason]", "Write why you're removing this parent."
    assert GuardianLink.exists?(parent: tom, learner: chloe)

    assert_difference("GuardianLink.count", -1) do
      post admin_account_child_parent_removal_path(lisa, chloe), params: { parent_id: tom.id, reason: "Separation order shown." }
    end
    assert_redirected_to admin_student_path(lisa, anchor: "people")
    assert_not GuardianLink.exists?(parent: tom, learner: chloe)
    assert GuardianLink.exists?(parent: lisa, learner: chloe)
    assert Notification.exists?(user: tom, kind: "parent_removed")

    get admin_student_path(lisa)
    assert_select "#people", /Tom Lee removed as a parent of Chloe/
    # He writes in and asks why: his own page says it too.
    get admin_student_path(tom)
    assert_select "#people", /Tom Lee removed as a parent of Chloe by .*Separation order shown\./m
  end

  test "signed out, the removal is refused" do
    co_parent
    post admin_account_child_parent_removal_path(lisa, chloe), params: { parent_id: tom.id, reason: "x" }
    assert_redirected_to admin_sign_in_path
    assert GuardianLink.exists?(parent: tom, learner: chloe)
  end
end
