require "test_helper"

# Staff take a parent off a child (question P53, waits for Joshua): a reason, a record, the removed
# parent told, the child kept by the others. Only the parent link goes.
class Admin::ParentRemovalsTest < ActiveSupport::TestCase
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
  def staff = @staff ||= users(:daniel_two)

  def co_parent
    GuardianLink.find_or_create_by!(parent: lisa, learner: chloe)
    GuardianLink.find_or_create_by!(parent: tom, learner: chloe)
  end

  def remove(parent: tom, reason: "Lisa showed the separation order and asked.", by: staff)
    Admin::ParentRemovals.remove(child: chloe, parent: parent, reason: reason, by: by, now: Time.current)
  end

  test "it takes the parent off, records it, and tells the removed parent" do
    co_parent
    assert_difference("GuardianLink.count", -1) { assert_equal tom, remove }
    assert_not GuardianLink.exists?(parent: tom, learner: chloe)
    assert GuardianLink.exists?(parent: lisa, learner: chloe)

    record = ParentRemoval.sole
    assert_equal [ chloe, tom, staff, "Lisa showed the separation order and asked." ],
                 [ record.learner, record.parent, record.staff, record.note ]
    note = Notification.find_by!(user: tom, kind: "parent_removed")
    assert_equal "Chloe", note.data["learner_name"]
  end

  test "a reason is required" do
    co_parent
    assert_raises(Admin::Refused) { remove(reason: "  ") }
    assert GuardianLink.exists?(parent: tom, learner: chloe)
  end

  test "someone who isn't a parent of the child can't be removed" do
    GuardianLink.find_or_create_by!(parent: lisa, learner: chloe)
    e = assert_raises(Admin::Refused) { remove(parent: tom) }
    assert_match "isn't a parent", e.message
  end

  test "the last parent can't be removed" do
    GuardianLink.where(learner: chloe).where.not(parent: lisa).destroy_all
    GuardianLink.find_or_create_by!(parent: lisa, learner: chloe)
    e = assert_raises(Admin::Refused) { remove(parent: lisa) }
    assert_match "at least one parent", e.message
    assert GuardianLink.exists?(parent: lisa, learner: chloe)
  end
end
