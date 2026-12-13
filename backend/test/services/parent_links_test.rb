require "test_helper"

# "Add another parent" (spec, "Parents and children", 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa
# pays for her daughter Chloe's lessons with Daniel. She sends her husband Tom a link to join as
# Chloe's parent.
class ParentLinksTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])

  def refusal(&) = assert_raises(Requests::Refused, &)
  def invite = @invite ||= ParentLinks.create(lisa, chloe, now: now)
  def join(user = tom, at: now) = ParentLinks.accept(invite, user, now: at)

  test "Lisa makes a link that lasts 7 days, and gets the same one until it is used or ends" do
    assert_equal [ chloe, lisa, now + 7.days, nil ], [ invite.learner, invite.invited_by, invite.expires_at, invite.used_at ]
    assert_equal 10, invite.code.length
    assert invite.url.end_with?("/parent/#{invite.display_code}")
    assert GuardianLink.exists?(parent: lisa, learner: chloe), "Lisa counts as Chloe's first parent"

    assert_equal invite, ParentLinks.create(lisa, chloe, now: now + 6.days)
    assert_equal invite, ParentLinks.open_for(lisa, chloe, now: now + 6.days)
    assert_nil ParentLinks.open_for(lisa, chloe, now: now + 7.days)
    assert_not_equal invite, ParentLinks.create(lisa, chloe, now: now + 7.days)
  end

  test "Tom joins as Chloe's parent, and Lisa is told" do
    assert_equal [ :open, :open, :own ], [ tom, nil, lisa ].map { ParentLinks.state(invite, _1, now: now) }
    travel 1.second   # Tom's link is made after Lisa's
    assert_equal chloe, join

    link = GuardianLink.find_by!(parent: tom, learner: chloe)
    assert_equal lisa, link.invited_by
    assert_equal [ now, tom ], [ invite.reload.used_at, invite.used_by ]
    assert_includes tom.reload.roles, "parent"
    assert_equal [ chloe ], Children.of(tom)
    assert_equal [ lisa, tom ], ParentLinks.parents(chloe)
    note = Notification.find_by!(user: lisa, kind: "parent_joined")
    assert_equal({ "learner_name" => "Chloe", "parent_name" => "Tom Lee" }, note.data)
  end

  test "a link works once" do
    join
    assert_equal [ :already, :used, :used ], [ tom, users(:marcus), nil ].map { ParentLinks.state(invite, _1, now: now) }
    # Tom opening it again changes nothing.
    assert_no_difference([ "GuardianLink.count", "Notification.count" ]) { assert_equal chloe, join }
    error = refusal { join(users(:marcus)) }
    assert_equal [ "parent_link_closed", "This link has already been used. Ask Lisa for a new one." ], [ error.code, error.message ]
    assert_not GuardianLink.exists?(parent: users(:marcus), learner: chloe)
  end

  test "a link from a parent whose account is now switched off is closed: nobody joins and nobody is told" do
    invite
    lisa.update_columns(switched_off_at: now)

    assert_equal [ :closed, :closed ], [ tom, nil ].map { ParentLinks.state(invite, _1, now: now) }
    assert_no_difference([ "GuardianLink.where(parent: tom).count", "Notification.count" ]) do
      error = refusal { join }
      assert_equal [ "parent_link_closed", "This link has ended. Ask Lisa for a new one." ], [ error.code, error.message ]
    end

    lisa.update_columns(switched_off_at: nil)
    assert_equal chloe, join
  end

  test "a link ends after 7 days, and its sender can't join through it" do
    assert_equal :expired, ParentLinks.state(invite, tom, now: now + 7.days)
    error = refusal { join(at: now + 7.days) }
    assert_equal "This link ended on Sat 19 Dec. Ask Lisa for a new one.", error.message
    error = refusal { join(lisa) }
    assert_equal "This is your own link. Send it to the other parent: it works once, until Sat 19 Dec.", error.message
    assert_equal chloe, join(at: now + 7.days - 1.minute)
  end

  test "a child has at most 4 parents" do
    invite
    others = %w[ann ben].map { User.create!(email: "#{_1}@example.sg", name: _1.capitalize, roles: []) }
    others.each { GuardianLink.create!(parent: _1, learner: chloe) }
    assert_not ParentLinks.full?(chloe)
    join
    assert ParentLinks.full?(chloe)

    late = ParentInvite.create!(learner: chloe, invited_by: lisa, expires_at: now + 7.days)
    assert_equal :full, ParentLinks.state(late, users(:marcus), now: now)
    error = refusal { ParentLinks.accept(late, users(:marcus), now: now) }
    assert_equal [ "parent_link_closed", "Chloe already has 4 parents, the most a child can have." ], [ error.code, error.message ]
    error = refusal { ParentLinks.create(tom, chloe, now: now) }
    assert_equal [ "parent_limit", "Chloe already has 4 parents, the most a child can have." ], [ error.code, error.message ]
  end

  test "Lisa can remove Tom, whom she added; Tom can't remove Lisa" do
    join
    assert_equal [ [ tom ], [] ], [ lisa, tom ].map { ParentLinks.removable_by(_1, chloe) }
    error = refusal { ParentLinks.remove(tom, chloe, lisa.id) }
    assert_equal [ "parent_remove", "You can only remove a parent you added." ], [ error.code, error.message ]
    assert_equal "parent_remove", refusal { ParentLinks.remove(lisa, chloe, lisa.id) }.code

    assert_equal tom, ParentLinks.remove(lisa, chloe, tom.id)
    assert_not GuardianLink.exists?(parent: tom, learner: chloe)
    assert_empty Children.of(tom)
    assert_equal [ chloe ], Children.of(lisa)
    note = Notification.find_by!(user: tom, kind: "parent_removed")
    assert_equal({ "learner_name" => "Chloe", "parent_name" => "Lisa Moh" }, note.data)
  end

  test "a parent can take the child off their own list, unless they pay for the child's lessons" do
    join
    # Lisa pays for Chloe's lessons; Tom pays for nothing yet.
    assert_equal [ false, true ], [ lisa, tom ].map { Children.removable?(_1, chloe) }
    assert_equal "child_in_use", refusal { Children.remove(lisa, chloe) }.code

    assert_no_difference("Learner.count") { Children.remove(tom, chloe) }
    assert_empty Children.of(tom)
    assert_equal [ lisa ], ParentLinks.parents(chloe)
  end

  test "a second parent who has booked for the child keeps the child on their list" do
    join
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: tom, learner: chloe, joined_on: Date.new(2026, 12, 12))
    assert_not Children.removable?(tom, chloe)
    assert_equal "child_in_use", refusal { Children.remove(tom, chloe) }.code
    # Removed by Lisa, he still sees the child he pays a coach for.
    ParentLinks.remove(lisa, chloe, tom.id)
    assert_equal [ chloe ], Children.of(tom)
  end
end
