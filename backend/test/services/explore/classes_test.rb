require "test_helper"
require Rails.root.join("test/support/explore_world")

# "Group classes" in Find a coach (slice 11, piece 9): the "Anyone" classes of the coaches Find a coach lists, for
# the sport picked, nearest first with an area and soonest first without.
class Explore::ClassesTest < ActiveSupport::TestCase
  include ExploreWorld

  NOW = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 10:00")

  setup { travel_to(NOW) }

  def classes(user = nil, **args) = Explore::Classes.call(user, now: NOW, **args)
  def titles(user = nil, **args) = classes(user, **args).map { _1.item.title }

  test "a row says the class, its coach, time, place, places left and price, and opens the class page" do
    coach = make_coach("Ada Low")
    group_class = make_class(coach, "Beginners' clinic")
    row = classes.sole

    assert_equal "With Ada Low", row.coach_line
    assert_equal [ "Beginners' clinic", "Kallang Tennis Centre", "2 of 2 places left", "/g/#{group_class.shared_code}" ],
                 row.item.to_h.values_at(:title, :location_name, :places_line, :path)
    assert_equal "Wed 16 Dec, 8:00 am · 1 h", row.item.when_line
    assert_equal "Each student pays S$90 with 1 in the class or S$60 with 2.", row.item.price_line
    assert_nil row.distance_line
  end

  test "soonest first without an area, across coaches" do
    make_class(make_coach("Ada Low"), "Later", days: 3)
    make_class(make_coach("Ben Tan"), "Sooner", days: 1)
    assert_equal %w[Sooner Later], titles
  end

  test "with an area, the nearest class first, and a class without a position after those with one" do
    ada = make_coach("Ada Low")
    put_class_at(make_class(ada, "Far", days: 3), :farrer)
    put_class_at(make_class(ada, "Near", days: 2), :kallang)
    make_class(ada, "Typed place", days: 1)

    rows = classes(area: "kallang")
    assert_equal [ "Near", "Far", "Typed place" ], rows.map { _1.item.title }
    assert_match(/\A(Under 1 km|About \d+ km) from Kallang\z/, rows.first.distance_line)
    assert_nil rows.last.distance_line
    assert_equal [ "Typed place", "Near", "Far" ], titles, "the area alone orders by distance; without it, soonest first"
  end

  test "the sport picked keeps its classes; the tags don't narrow them" do
    coach = make_coach("Ada Low", rates: { "Tennis" => 8000, "Padel" => 5000 })
    make_class(coach, "Tennis clinic")
    make_class(coach, "Padel clinic", sport: "Padel")

    assert_equal [ "Padel clinic" ], titles(sport: "padel")
    assert_equal [ "Padel clinic", "Tennis clinic" ], titles.sort
  end

  test "a hidden coach's classes, past ones and those only for people with the link are left out" do
    listed = make_coach("Ada Low")
    make_class(listed, "Open")
    make_class(listed, "Link only", listed: false)
    past = make_class(listed, "Past", days: 1)
    hidden = make_coach("Pointy")
    make_class(hidden, "Pointy's clinic")
    give_points(hidden, 5)
    assert_equal [ "Open", "Past" ], titles.sort

    travel_to(past.starts_at + 1.minute) do
      assert_equal [ "Open" ], Explore::Classes.call(nil, now: Time.current).map { _1.item.title }
    end
  end

  test "a class hidden from this login isn't listed for it, and a full class says so" do
    coach = make_coach("Ada Low")
    hidden = make_class(coach, "Hidden from Priya")
    full = make_class(coach, "Full clinic")
    GroupClassHiding.create!(group_class: hidden, learner: learners(:priya))
    %i[nina marcus].each { GroupClassPlace.create!(group_class: full, learner: learners(_1), payer: users(_1)) }

    assert_equal [ "Full clinic" ], titles(users(:priya))
    assert_equal [ "Full clinic", "Hidden from Priya" ], titles.sort, "signed out, nothing is hidden"
    assert_match(/\AFull/, classes.find { _1.item.title == "Full clinic" }.item.places_line)
  end
  test "someone a login pays one coach for hides that coach's classes, not another coach's" do
    ada, ben = make_coach("Ada Low"), make_coach("Ben Tan")
    kid = Learner.create!(name: "Kid", birth_year: 2016)
    CoachStudent.create!(coach_profile: ada, payer: users(:priya), learner: kid, joined_on: "2026-01-01")
    [ make_class(ada, "Ada's"), make_class(ben, "Ben's") ].each { GroupClassHiding.create!(group_class: _1, learner: kid) }

    assert_equal [ "Ben's" ], titles(users(:priya))
    assert_equal [ "Ada's", "Ben's" ], titles.sort
  end

  test "each weekly class shows once, with its next week that is still open, unless it is hidden from the login" do
    coaches = [ make_coach("Ada Low"), make_coach("Ben Tan") ]
    coaches.each { |coach| make_class(coach, "#{coach.user.name}'s", repeats: true) }
    ada, ben = coaches.map { _1.group_class_series.sole }
    ben.group_classes.order(:starts_at).first.update!(status: "cancelled", cancelled_reason: "coach")

    assert_equal [ [ "Ada Low's", "2026-12-16" ], [ "Ben Tan's", "2026-12-23" ] ],
                 GroupClasses::Listed.classes(coaches, nil, now: NOW).map { [ _1.title, _1.starts_at.to_date.iso8601 ] }
    assert_equal [ "Every Wednesday, 8:00 am · 1 h" ] * 2, classes.map { _1.item.when_line }

    GroupClassHiding.create!(group_class_series: ada, learner: learners(:priya))
    assert_equal [ "Ben Tan's" ], titles(users(:priya))
  end
end
