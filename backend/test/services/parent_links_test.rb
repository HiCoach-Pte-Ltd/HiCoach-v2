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

  test "every other parent of the child is told of the one who joins, whoever sent the link" do
    travel_to now   # each link below is made after the one before
    join
    travel 1.second
    ana = User.create!(email: "ana@example.sg", name: "Ana Lee", roles: [])
    ParentLinks.accept(ParentLinks.create(tom, chloe, now: Time.current), ana, now: Time.current)
    told = ->(user) { Notification.where(user: user, kind: "parent_joined").order(:created_at).map { _1.data["parent_name"] } }
    assert_equal [ [ "Tom Lee", "Ana Lee" ], [ "Ana Lee" ], [] ], [ lisa, tom, ana ].map(&told)

    # A parent whose account is switched off isn't shown on the child's page, and hears nothing.
    travel 1.second
    tom.update_columns(switched_off_at: Time.current)
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), User.create!(email: "ben@example.sg", name: "Ben Lee", roles: []),
                       now: Time.current)
    assert_equal [ [ "Tom Lee", "Ana Lee", "Ben Lee" ], [ "Ana Lee" ], [ "Ben Lee" ] ], [ lisa, tom, ana ].map(&told)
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

  test "a second parent who has booked for the child keeps the child on their list" do
    join
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: tom, learner: chloe, joined_on: Date.new(2026, 12, 12))
    # Removed by Lisa, he still sees the child he pays a coach for.
    ParentLinks.remove(lisa, chloe, tom.id)
    assert_equal [ chloe ], Children.of(tom)
    # So the notice doesn't say that she is gone, and there is no button left that does nothing.
    assert_equal "You're no longer Chloe's parent on HiCoach.", Student::ChildrenPage.removed_notice(tom, chloe)
    row = Student::ChildrenPage.new(tom, now: now).children.sole
    assert_equal [ false, NO_LONGER ], [ row.removable, row.full_line ]
  end

  # P53: what holds one of two parents ends, so the page says when.
  test "a co-parent who pays for a lesson still to come reads that they can leave after it" do
    join
    travel_to(now) { create_confirmed(learner: :chloe, payer: tom, starts_at: now + 2.days, ends_at: now + 2.days + 1.hour) }
    line = "You pay for a lesson or class of Chloe's that is still to come. Once nothing is left to come, you can remove Chloe."
    page = Student::ChildrenPage.new(tom, now: now)
    assert_equal line, page.kept_line(page.children.sole)
    assert_equal line, travel_to(now) { refusal { Children.remove(tom, chloe) } }.message
  end

  # P53: a co-parent is held by a lesson still to come, not by one that is over.
  test "a co-parent can leave once the lessons they paid for are over, not while one is still ahead" do
    join
    lesson = travel_to(now) do
      create_confirmed(learner: :chloe, payer: tom, starts_at: now + 2.days, ends_at: now + 2.days + 1.hour)
    end
    # As every booking does (LessonLinks::Confirm). It stays for good, and doesn't hold him.
    CoachStudent.create!(coach_profile: lesson.coach_profile, payer: tom, learner: chloe, joined_on: now.to_date)
    assert_not Children.removable?(tom, chloe, now: now), "an upcoming lesson he pays for holds him"

    lesson.update_columns(starts_at: now - 2.days, ends_at: now - 2.days + 1.hour, status: "completed")
    assert Children.removable?(tom, chloe, now: now), "once it is over and nothing is still ahead, he can leave"
    assert_difference(-> { GuardianLink.where(parent: tom, learner: chloe).count }, -1) { Children.remove(tom, chloe) }
    assert_equal [ lisa ], ParentLinks.parents(chloe)
    # He paid for the (now past) lesson, so Chloe still shows on his list, as a removed parent's does.
    assert_equal [ chloe ], Children.of(tom)
  end

  # P53: money about a lesson that is over doesn't hold him, and it stays his.
  test "a co-parent who left still owes, pays, disagrees, is paid back and is told, for the lessons they booked" do
    join
    give_card(tom)
    travel_to now
    paid, owed = [ 5, 2 ].map do |hours|
      create_confirmed(learner: :chloe, payer: tom, starts_at: now - hours.hours, ends_at: now - (hours - 1).hours)
    end
    staff = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ])
    StaffMember.create!(email: staff.email, user: staff, approves_payouts: true)
    with_payments do |bank|
      Payments::Charge.new(paid, now: now).call
      bank.decline_with = "issuer_declined"
      Payments::Unpaid.record(owed, Payments::Charge.new(owed, now: now).call, now: now)
      bank.decline_with = nil
      [ paid, owed ].each { _1.update!(status: "completed") }

      Children.remove(tom, chloe)
      assert_not GuardianLink.exists?(parent: tom, learner: chloe)
      assert_equal [ owed.id, paid.id ].sort, Family.lessons(tom).ids.sort

      assert UnpaidCharge.owing_by?(tom)
      assert Payments::Unpaid.pay(tom, now: now).sole.paid?
      assert_equal [ 8000, 8000 ], bank.captured.map(&:last)

      disagreement = Disagreements::Write.new(paid.reload, user: tom, side: "student", text: "Nobody came.", now: now).call
      Notification.delete_all
      Disagreements::Decide.new(disagreement, choice: "refunded-60", decision: "The photos show it.", by: staff, now: now).call
      back = paid.card_payments.sole.card_refunds.sole
      Payments::SendRefund.new(back).call
      assert_equal [ 8000, "sent" ], [ back.amount_cents, back.reload.status ]
      assert_equal [ paid ], Notification.where(user: tom).map(&:lesson)
    end
  end

  test "a weekly class holds a co-parent while it runs, not once it has ended" do
    join
    daniel = coach_profiles(:daniel)
    series = GroupClassSeries.create!(coach_profile: daniel, sport: sports(:tennis), title: "Clinic", weekday: 3, start_minute: 480, duration_minutes: 60,
                                      starts_on: Date.new(2026, 12, 16), location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1)
    GroupClassMember.create!(learner: chloe, payer: tom, group_class_series: series)
    assert_not Children.removable?(tom, chloe, now: now)
    series.update_columns(status: "ended")
    assert Children.removable?(tom, chloe, now: now)
  end

  # P53: a shut co-parent doesn't count, so a parent leaving by themselves can't
  # strand a child with nobody. The only open parent follows the only-parent rule.
  test "a class place holds a co-parent while it is still being paid for or given to them, not once it is let go" do
    join
    group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), title: "Clinic", starts_at: t("2026-12-20 10:00"),
                                     ends_at: t("2026-12-20 11:00"), location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1)
    place = GroupClassPlace.create!(group_class: group_class, learner: chloe, payer: tom, status: "paying")
    %w[paying giving confirmed].each do |status|
      place.update!(status: status)
      assert_not Children.removable?(tom, chloe, now: now), status
    end
    place.update!(status: "cancelled")
    assert Children.removable?(tom, chloe, now: now)
  end

  test "a co-parent leaving can't strand an unused child whose only other parent is shut" do
    join
    ethan = Children.add(lisa, name: "Ethan", birth_year: Children.years(now).first, now: now)
    GuardianLink.create!(parent: tom, learner: ethan)
    lisa.update!(closed_at: now)

    assert_not Children.other_parents?(tom, ethan), "a shut co-parent doesn't count"
    assert_difference("Learner.count", -1) { Children.remove(tom, ethan) }
    assert_not Learner.exists?(ethan.id)
  end

  test "a co-parent leaving a used child whose only other parent is shut is refused, not stranded" do
    join
    ethan = Children.add(lisa, name: "Ethan", birth_year: Children.years(now).first, now: now)
    GuardianLink.create!(parent: tom, learner: ethan)
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: lisa, learner: ethan, joined_on: Date.new(2026, 12, 12))
    lisa.update!(closed_at: now)

    assert_not Children.removable?(tom, ethan, now: now)
    assert_equal "child_in_use", refusal { Children.remove(tom, ethan) }.code
    assert Learner.exists?(ethan.id)
  end

  # P53: a co-parent who paid for a lesson keeps the child on their list after they
  # stop being a parent, so the sentence says that, not that the child comes off their list.
  test "removing a co-parent who paid says what really happens" do
    join
    travel_to(now) { create_confirmed(learner: :chloe, payer: tom, starts_at: now - 2.days, ends_at: now - 2.days + 1.hour, status: "completed") }
    row = Student::ChildrenPage.new(tom, now: now).children.find { _1.name == "Chloe" }
    assert row.removable, "nothing still to come, so he can stop being a parent"
    lines = Student::ChildrenPage.new(tom, now: now).remove_lines(row)
    assert_match "You stop being Chloe's parent", lines.first
    assert_match "stays on your list", lines.last
    assert_no_match(/comes off your list/, lines.join(" "))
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
    assert_no_difference("Lesson.count") { assert_equal [ "not_parent", NO_LONGER ], refusal { book.(tom) }.then { [ _1.code, _1.message ] } }
    assert_difference("Lesson.count", 1) { book.(lisa) }

    page = Student::ChildrenPage.new(tom, now: now).children.sole
    assert_equal [ nil, NO_LONGER, [] ], [ page.invite_path, page.full_line, page.parents ]
    assert_not_includes Student::BookingPage.new(coach_profiles(:daniel), tom, now: now).people.map(&:last), "Chloe"
  end

  test "a class's page and a booking offer a removed parent who paid only himself, whatever Chloe has on" do
    remove_tom_who_paid
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    create = lambda do |**more|
      params = { duration_minutes: 60, location_name: "Kallang", capacity: 4, min_students: 1, rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }.merge(more)
      GroupClasses::Create.new(coach_profiles(:mei), ActionController::Parameters.new(params), now: now).call
    end
    CoachSport.create!(coach_profile: coach_profiles(:mei), sport: sports(:tennis), hourly_rate_cents: 8000)
    # At the time of Chloe's lesson with Daniel on Sat 19 Dec.
    group_class = create.(starts_at: "2026-12-19T11:00:00+08:00")
    page = ->(user, shown = group_class) { GroupClasses::Page.new(shown, user, now: now) }
    assert_match(/overlaps with Chloe's lesson/, page.(lisa).weekly_line)
    assert_nil page.(tom).weekly_line
    assert_equal [ [ false, false ], [ true, true ] ], [ lisa, tom ].map { [ page.(_1).myself_ticked?, page.(_1).myself_waits? ] }

    # The same once he comes every week himself, and gave one up.
    weekly = create.(starts_at: "2026-12-20T15:00:00+08:00", repeats: true)
    himself = Learner.create!(name: "Tom Lee", user: tom)
    GroupClassMember.create!(group_class_series: weekly.group_class_series, learner: himself, payer: tom, status: "confirmed")
    assert page.(tom, weekly).away?
    assert page.(tom, weekly).myself_ticked?

    # A child of his own has a place: Chloe isn't the one left to add.
    [ tom, lisa ].each { |parent| Children.add(parent, name: "Zoe", birth_year: "2018", now: now) }
    zoes = Learner.where(name: "Zoe").to_h { |zoe| [ zoe.guardian_links.sole.parent, zoe ] }
    zoes.each { |parent, zoe| group_class.places.create!(learner: zoe, payer: parent, status: "confirmed") }
    assert_equal [ "Chloe", nil ], [ lisa, tom ].map { page.(_1).child_left(GroupClasses::Join) }

    book = ->(user) { Requests::Book.new(user, coach_profiles(:daniel), times: [], now: now, learner_id: chloe.id, location_name: "Kallang").known_learner }
    assert_equal [ chloe, nil ], [ lisa, tom ].map(&book)
  end

  test "a removed parent can't remove a parent who joined through his link" do
    join
    GuardianLink.create!(parent: users(:marcus), learner: chloe, invited_by: tom)
    ParentLinks.remove(lisa, chloe, tom.id)
    assert_equal "not_parent", refusal { ParentLinks.remove(tom, chloe, users(:marcus).id) }.code
    assert_equal [ lisa, users(:marcus) ], ParentLinks.parents(chloe)
  end

  test "a parent added by a parent Lisa removed stays, and Lisa can remove them too" do
    marcus = users(:marcus)
    join
    GuardianLink.create!(parent: marcus, learner: chloe, invited_by: tom)
    other = Learner.create!(name: "Ella")
    GuardianLink.create!(parent: marcus, learner: other, invited_by: tom)
    assert_equal [ tom ], ParentLinks.removable_by(lisa, chloe)
    assert_equal "parent_remove", refusal { ParentLinks.remove(lisa, chloe, marcus.id) }.code

    ParentLinks.remove(lisa, chloe, tom.id)
    assert_equal [ lisa, marcus ], ParentLinks.parents(chloe)
    assert_equal [ marcus ], ParentLinks.removable_by(lisa, chloe)
    assert_empty ParentLinks.removable_by(marcus, chloe)
    assert_equal tom, GuardianLink.find_by!(parent: marcus, learner: other).invited_by, "another child's parents aren't Lisa's to remove"

    ParentLinks.remove(lisa, chloe, marcus.id)
    assert_equal [ lisa ], ParentLinks.parents(chloe)
  end

  test "a parent who left and came back through the other one's link can't remove themself, so the child always has a parent" do
    zoe = Children.add(lisa, name: "Zoe", birth_year: "2018", now: now)
    ParentLinks.accept(ParentLinks.create(lisa, zoe, now: now), tom, now: now)
    Children.remove(lisa, zoe)
    ParentLinks.accept(ParentLinks.create(tom, zoe, now: now), lisa, now: now)
    ParentLinks.remove(lisa, zoe, tom.id)
    assert_equal "parent_remove", refusal { ParentLinks.remove(lisa, zoe, lisa.id) }.code
    assert_equal [ lisa ], ParentLinks.parents(zoe)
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
