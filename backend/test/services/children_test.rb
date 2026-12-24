require "test_helper"

# The children a parent books for (spec, "Parents and children", 9 Dec 2026). Sat 12 Dec 2026,
# 8:45 am: Lisa pays for her daughter Chloe, born in 2017, who has lessons with Daniel. Tom has no
# children on HiCoach yet.
class ChildrenTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])

  def add(user, name, year) = Children.add(user, name: name, birth_year: year, now: now)
  def refusal(&) = assert_raises(Requests::Refused, &)

  test "the birth years offered run from this year back 17, in Singapore time" do
    assert_equal (2009..2026).to_a.reverse, Children.years(now)
    assert_equal [ 2026, nil, nil, 2009, nil, nil ], [ "2026", "2027", "2008", 2009, "abc", nil ].map { Children.year(_1, now) }
    # 1:00 am on 1 Jan 2027 in Singapore is still 31 Dec in UTC.
    assert_equal 2027, Children.years(Time.utc(2026, 12, 31, 17)).first
    assert_equal "9 this year", Copy.age_this_year(2017, now)
    assert_equal "10 this year", Copy.age_this_year(2017, Time.utc(2026, 12, 31, 17))
  end

  test "a parent adds a child with a name and a birth year" do
    mia = add(tom, "  Mia   Lee ", "2018")
    assert_equal [ "Mia Lee", 2018, nil ], [ mia.name, mia.birth_year, mia.user ]
    assert GuardianLink.exists?(parent: tom, learner: mia)
    assert_includes tom.reload.roles, "parent"
    assert_equal [ mia ], Children.of(tom)
    assert_equal [ chloe ], Children.of(lisa)
  end

  test "a child needs a name, one of the years offered, and a name the parent hasn't used" do
    assert_no_difference([ "Learner.count", "GuardianLink.count" ]) do
      error = refusal { add(tom, " ", "2018") }
      assert_equal [ "child_name", "Type your child's name, up to 80 characters." ], [ error.code, error.message ]
      assert_equal "child_name", refusal { add(tom, "a" * 81, "2018") }.code
      error = refusal { add(tom, "Mia", "") }
      assert_equal [ "child_birth_year", "Choose Mia's birth year." ], [ error.code, error.message ]
      assert_equal "child_birth_year", refusal { add(tom, "Mia", "2008") }.code
      error = refusal { add(lisa, "chloe", "2017") }
      assert_equal [ "child_twice", "You already have a child called Chloe." ], [ error.code, error.message ]
    end
    # Two parents can each have a child of the same name.
    assert_not_equal chloe, add(tom, "Chloe", "2017")
  end

  test "typing a child's name while booking finds the parent's child, or adds a new one with a birth year" do
    assert_equal chloe, Children.find_or_add(lisa, name: " chloe ", birth_year: nil, now: now)
    assert GuardianLink.exists?(parent: lisa, learner: chloe)
    # A year typed for a child who has one changes nothing; it fills a missing one.
    Children.find_or_add(lisa, name: "Chloe", birth_year: "2016", now: now)
    assert_equal 2017, chloe.reload.birth_year
    chloe.update!(birth_year: nil)
    Children.find_or_add(lisa, name: "Chloe", birth_year: "2016", now: now)
    assert_equal 2016, chloe.reload.birth_year

    assert_no_difference("Learner.count") do
      assert_equal "child_birth_year", refusal { Children.find_or_add(lisa, name: "Ethan", birth_year: "", now: now) }.code
    end
    ethan = Children.find_or_add(lisa, name: "Ethan", birth_year: "2019", now: now)
    assert_equal [ "Ethan", 2019 ], [ ethan.name, ethan.birth_year ]
    assert_equal [ chloe, ethan ], Children.of(lisa)
  end

  test "a parent changes a child's name and birth year" do
    Children.change(lisa, chloe, name: "Chloe Moh", birth_year: "2016", now: now)
    assert_equal [ "Chloe Moh", 2016 ], chloe.reload.then { [ _1.name, _1.birth_year ] }
    # Her own name in another case isn't "twice".
    Children.change(lisa, chloe, name: "chloe moh", birth_year: "2016", now: now)
    assert_equal "chloe moh", chloe.reload.name

    ethan = add(lisa, "Ethan", "2019")
    assert_equal "child_twice", refusal { Children.change(lisa, ethan, name: "Chloe Moh", birth_year: "2019", now: now) }.code
    assert_equal "child_name", refusal { Children.change(lisa, ethan, name: "", birth_year: "2019", now: now) }.code
    assert_equal "child_birth_year", refusal { Children.change(lisa, ethan, name: "Ethan", birth_year: "", now: now) }.code
    assert_equal [ "Ethan", 2019 ], ethan.reload.then { [ _1.name, _1.birth_year ] }
  end

  test "a year no longer offered stays allowed while it is the child's own" do
    chloe.update!(birth_year: 2005)
    Children.change(lisa, chloe, name: "Chloe M", birth_year: "2005", now: now)
    assert_equal [ "Chloe M", 2005 ], chloe.reload.then { [ _1.name, _1.birth_year ] }
    assert_equal "child_birth_year", refusal { Children.change(lisa, chloe, name: "Chloe M", birth_year: "2004", now: now) }.code
  end

  test "a child who never had a lesson or class can be removed; one who has stays" do
    error = refusal { Children.remove(lisa, chloe) }
    assert_equal [ "child_in_use", "Chloe has had a lesson or class booked, so Chloe can't be removed." ], [ error.code, error.message ]
    assert Children.used?(chloe)

    ethan = add(lisa, "Ethan", "2019")
    assert_not Children.used?(ethan)
    assert_difference([ "Learner.count", "GuardianLink.count" ], -1) { Children.remove(lisa, ethan) }
    assert_equal [ chloe ], Children.of(lisa)
  end

  test "a child with only a holiday set can still be removed, and the holiday goes too" do
    ethan = add(lisa, "Ethan", "2019")
    StudentHoliday.create!(learner: ethan, set_by: lisa, starts_on: "2026-12-20", ends_on: "2026-12-27")
    assert_difference([ "Learner.count", "StudentHoliday.count" ], -1) { Children.remove(lisa, ethan) }
  end

  test "with another parent linked, removing takes away only this parent's link" do
    mia = add(tom, "Mia", "2018")
    GuardianLink.create!(parent: lisa, learner: mia)
    assert_no_difference("Learner.count") { Children.remove(tom, mia) }
    assert_empty Children.of(tom)
    assert_includes Children.of(lisa), mia
  end

  # A switched-off account may be switched on again, so the child stays for the other parent; only the
  # leaving parent's link goes, even for a child that never had a lesson (question P53, waits for Joshua).
  test "a switched-off co-parent keeps an unused child; only the leaving parent's link goes" do
    mia = add(tom, "Mia", "2018")
    GuardianLink.create!(parent: lisa, learner: mia)
    lisa.update!(switched_off_at: now)
    assert_no_difference("Learner.count") { Children.remove(tom, mia) }
    assert_not GuardianLink.exists?(parent: tom, learner: mia), "the leaving parent's link goes"
    assert GuardianLink.exists?(parent: lisa, learner: mia), "the switched-off parent keeps the child"
  end

  # A closed account can never come back, so an unused child with no other living parent is deleted.
  test "a closed co-parent lets an unused child go" do
    mia = add(tom, "Mia", "2018")
    GuardianLink.create!(parent: lisa, learner: mia)
    lisa.update!(closed_at: now)
    assert_difference("Learner.count", -1) { Children.remove(tom, mia) }
  end
end
