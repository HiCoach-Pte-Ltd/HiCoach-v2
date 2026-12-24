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

  test "a parent whose account is switched off or closed isn't shown as a parent, and takes none of the 4 places" do
    travel 1.second
    join
    2.times do |i|
      travel 1.second   # so they are listed in the order they joined
      GuardianLink.create!(parent: User.create!(email: "p#{i}@example.sg", name: "Parent #{i}", roles: []), learner: chloe)
    end
    page = -> { Student::ChildrenPage.new(lisa, now: now).children.find { _1.id == chloe.id } }
    assert_equal [ "Parents: you, Tom Lee, Parent 0, and Parent 1.", [ "Remove Tom Lee as a parent" ], "Chloe already has 4 parents, the most a child can have." ],
                 [ page.call.parents_line, page.call.others.map(&:label), page.call.full_line ]

    %i[switched_off_at closed_at].each do |shut|
      tom.update_columns(shut => now)
      assert_equal [ "Parents: you, Parent 0, and Parent 1.", [], nil ], [ page.call.parents_line, page.call.others, page.call.full_line ]
      fresh = ParentLinks.create(lisa, chloe, now: now)
      assert_equal :open, ParentLinks.state(fresh, users(:marcus), now: now)

      # Switched on again, Tom is a parent as before.
      tom.update_columns(shut => nil)
      assert_equal "Parents: you, Tom Lee, Parent 0, and Parent 1.", page.call.parents_line
      assert_equal :full, ParentLinks.state(fresh, users(:marcus), now: now)
    end
  end

  test "a link from a parent whose account is now switched off is closed: nobody joins and nobody is told" do
    invite
    lisa.update_columns(switched_off_at: now)

    assert_equal [ :closed, :closed ], [ tom, nil ].map { ParentLinks.state(invite, _1, now: now) }
    assert_no_difference([ "GuardianLink.where(parent: tom).count", "Notification.count" ]) do
      error = refusal { join }
      assert_equal [ "parent_link_closed", "This link has ended. Ask one of the child's parents for a new one." ], [ error.code, error.message ]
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

  test "a second parent with a lesson still to come can't leave the child yet (P53)" do
    travel_to(now) do
      join
      create_confirmed(learner: :chloe, payer: tom, starts_at: now + 3.days, ends_at: now + 3.days + 1.hour)
      assert_not Children.removable?(tom, chloe, now: now)
      assert_equal "child_in_use", refusal { Children.remove(tom, chloe, now: now) }.code
    end
  end

  test "a second parent whose bookings are all over can leave the child, coach link and all (P53)" do
    travel_to(now) do
      join
      # A coach link and a lesson that is over: before P53 either kept the child; now neither is "still to come".
      CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: tom, learner: chloe, joined_on: Date.new(2026, 12, 1))
      create_confirmed(learner: :chloe, payer: tom, status: "completed", starts_at: now - 3.days, ends_at: now - 3.days + 1.hour)
      assert Children.removable?(tom, chloe, now: now)
      assert_no_difference("Learner.count") { Children.remove(tom, chloe, now: now) }
      assert_equal [ lisa ], ParentLinks.parents(chloe)
      # He still sees the child he paid a coach for, in his list.
      assert_equal [ chloe ], Children.of(tom)
    end
  end

  test "the page tells a co-parent why they can't leave yet (P53)" do
    travel_to(now) do
      join # Lisa has fixture lessons to come for Chloe; Tom is now a parent too.
      child = Student::ChildrenPage.new(lisa, now: now).children.find { _1.id == chloe.id }
      assert_not child.removable
      assert_equal "You still pay for a lesson or class of Chloe's that is still to come, so you can leave Chloe once that's over.", child.kept_line
    end
  end

  # Tom has paid Daniel for a lesson of Chloe's, so she stays on his list after Lisa removes him.
  def remove_tom_who_paid
    join
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: tom, learner: chloe, joined_on: Date.new(2026, 12, 12))
    ParentLinks.remove(lisa, chloe, tom.id)
  end

  NO_LONGER = "You're no longer Chloe's parent on HiCoach. To book for Chloe or change anything of Chloe's, ask another of Chloe's parents for a link."

  test "a removed parent who paid for a lesson can't make himself Chloe's parent again" do
    remove_tom_who_paid
    assert_no_difference([ "GuardianLink.count", "ParentInvite.count", "Learner.count" ]) do
      error = refusal { ParentLinks.create(tom, chloe, now: now) }
      assert_equal [ "not_parent", NO_LONGER ], [ error.code, error.message ]
      assert_equal "not_parent", refusal { Children.find_or_add(tom, name: "chloe", birth_year: "2017", now: now) }.code
    end
    assert_empty Family.lessons(tom)
  end

  test "a removed parent who paid for a lesson can't book for Chloe, change her or set her a holiday" do
    remove_tom_who_paid
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    assert_equal "not_parent", refusal { Children.change(tom, chloe, name: "Zoe", birth_year: "2017", now: now) }.code
    assert_equal "Chloe", chloe.reload.name
    assert_not_includes StudentHolidays.people(tom), chloe
    starts_at = Requests::Book.starts(coach_profiles(:daniel), Date.new(2026, 12, 14), length: 60, now: now,
                                      diary: Coach::FreeSlots::Diary.new(coach_profiles(:daniel), from: now.to_date, to: Requests::Book.last_date(now))).find(&:last).first
    book = lambda do |user|
      Requests::Book.new(user, coach_profiles(:daniel), times: [ starts_at ], now: now, learner_id: chloe.id, location_name: "Kallang").call
    end
    assert_no_difference("Lesson.count") { assert_equal "book_who", refusal { book.(tom) }.code }
    assert_difference("Lesson.count", 1) { book.(lisa) }

    page = Student::ChildrenPage.new(tom, now: now).children.sole
    assert_equal [ nil, NO_LONGER, [] ], [ page.invite_path, page.full_line, page.parents ]
    # A removed parent can't "remove" the child (it only shows because he paid), and sees no "stays
    # on your list" line: the not-a-parent line above says what happened instead (P53).
    assert_not page.removable
    assert_nil page.kept_line
    assert_not_includes Student::BookingPage.new(coach_profiles(:daniel), tom, now: now).people.map(&:last), "Chloe"
  end

  test "a removed parent can't remove a parent who joined through his link" do
    join
    GuardianLink.create!(parent: users(:marcus), learner: chloe, invited_by: tom)
    ParentLinks.remove(lisa, chloe, tom.id)
    assert_equal "not_parent", refusal { ParentLinks.remove(tom, chloe, users(:marcus).id) }.code
    assert_equal [ lisa, users(:marcus) ], ParentLinks.parents(chloe)
  end

  test "a link a parent made is closed once they are no longer the child's parent" do
    join
    toms = ParentLinks.create(tom, chloe, now: now)
    assert_equal :open, ParentLinks.state(toms, users(:marcus), now: now)
    ParentLinks.remove(lisa, chloe, tom.id)

    assert_equal [ :closed, :closed, :closed ], [ users(:marcus), nil, tom ].map { ParentLinks.state(toms, _1, now: now) }
    error = refusal { ParentLinks.accept(toms, users(:marcus), now: now) }
    assert_equal [ "parent_link_closed", "This link has ended. Ask one of the child's parents for a new one." ], [ error.code, error.message ]
    # Tom himself can't make a new one, so he is told why.
    assert_equal Copy.not_parent("Chloe"), refusal { ParentLinks.accept(toms, tom, now: now) }.message
    assert_equal [ lisa ], ParentLinks.parents(chloe)
  end

  test "a parent who pays for a child nobody is linked to yet still books, changes and sends a link" do
    GuardianLink.where(learner: chloe).delete_all
    assert_includes StudentHolidays.people(lisa), chloe
    assert_equal "Chloe", Children.change(lisa, chloe, name: "Chloe", birth_year: "2017", now: now).name
    assert_equal lisa, ParentLinks.create(lisa, chloe, now: now).invited_by
  end
end
