require "test_helper"
require Rails.root.join("test/support/explore_world")

class Explore::SearchTest < ActiveSupport::TestCase
  include ExploreWorld

  def self.now = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 10:00")
  NOW = now

  def search(**args) = Explore::Search.call(now: NOW, **args)
  def names(**args) = search(**args).cards.map(&:name)

  setup { travel_to(NOW) }

  test "a coach who can be booked is listed with the card's fields" do
    coach = make_coach("Ada Low", rates: { "Tennis" => 8000, "Pickleball" => 6000 }, tags: %w[kid_friendly balls_provided], verified: true)
    card = search.cards.sole

    assert_equal [ coach.id, "ada-low", "Ada Low", true ], card.to_h.values_at(:coach_id, :slug, :name, :badge).then { |id, slug, name, badge| [ id, slug, name, badge.seal ] }
    assert_equal [ { key: "pickleball", name: "Pickleball", rate_cents: 6000 }, { key: "tennis", name: "Tennis", rate_cents: 8000 } ], card.sports
    assert_equal [ { key: "balls_provided", label: "Balls provided" }, { key: "kid_friendly", label: "Kid-friendly" } ], card.tags,
                 "tags come in the order of CoachProfile::TAGS"
    assert_nil card.distance_km
    assert_nil card.photo_link
  end

  test "the card's sport lines: the sport picked, or the first two and how many more" do
    make_coach("Many Sports", rates: { "Tennis" => 8000, "Pickleball" => 6000, "Padel" => 5050 })

    assert_equal [ "Padel, S$50.50 an hour", "Pickleball, S$60 an hour", "and 1 more" ], search.cards.sole.sport_lines
    assert_equal [ "Tennis, S$80 an hour" ], search(sport: "tennis").cards.sole.sport_lines
    make_coach("One Sport")
    assert_equal [ "Tennis, S$80 an hour" ], search.cards.find { _1.name == "One Sport" }.sport_lines
  end

  test "a coach without a rate or without weekly hours is not listed" do
    make_coach("No Hours", hours: false)
    make_coach("No Rate", rates: {})
    CoachSport.create!(coach_profile: CoachProfile.find_by!(slug: "no-rate"), sport: Sport.find_or_create_by!(name: "Tennis"))
    assert_empty search.cards
  end

  test "a coach with 5 points is left out and comes back at 4" do
    coach = make_coach("Pointy")
    give_points(coach, 4)
    assert_equal [ "Pointy" ], names

    give_points(coach, 1, now: NOW - 5.hours)
    assert_empty names

    coach.penalty_points.standing.first.update!(removed_at: NOW, removed_by: users(:daniel), removed_note: "Mistake")
    assert_equal [ "Pointy" ], names
  end

  test "a coach whose account is switched off is left out" do
    coach = make_coach("Off Coach")
    assert_equal [ "Off Coach" ], names
    coach.user.update_columns(switched_off_at: NOW)
    assert_empty names
    coach.user.update_columns(switched_off_at: nil)
    assert_equal [ "Off Coach" ], names
  end

  test "the sport filter keeps coaches with a rate for it" do
    make_coach("Tennis Only")
    make_coach("Both", rates: { "Tennis" => 8000, "Pickleball" => 6000 })
    make_coach("Padel Only", rates: { "Padel" => 5000 })

    assert_equal [ "Both", "Padel Only", "Tennis Only" ], names.sort
    assert_equal [ "Both", "Tennis Only" ], names(sport: "tennis").sort
    assert_equal [ "Both" ], names(sport: "pickleball")
    assert_empty names(sport: "squash")
    assert_equal 3, search(sport: "").cards.size
  end

  test "tags narrow to coaches with every tag ticked" do
    make_coach("Kid And Balls", tags: %w[kid_friendly balls_provided])
    make_coach("Kid Only", tags: %w[kid_friendly])
    make_coach("Bare")

    assert_equal [ "Kid And Balls", "Kid Only" ], names(tags: %w[kid_friendly]).sort
    assert_equal [ "Kid And Balls" ], names(tags: %w[kid_friendly balls_provided])
    assert_empty names(tags: %w[kid_friendly court_provided])
    assert_empty names(tags: %w[no_such_tag])
    assert_equal 3, names(tags: []).size
  end

  test "Group lessons also finds a coach with an open class to come, and their card shows the tag" do
    make_coach("Ticked It", tags: %w[group_lessons])
    make_class(make_coach("Has A Class", tags: %w[kid_friendly]), "Clinic")
    make_class(make_coach("Link Only"), "Private clinic", listed: false)

    assert_equal [ "Has A Class", "Ticked It" ], names(tags: %w[group_lessons]).sort
    assert_equal [ "Has A Class" ], names(tags: %w[kid_friendly group_lessons])
    card = Explore::Search.call.cards.find { _1.name == "Has A Class" }
    assert_equal [ "Kid-friendly", "Group lessons" ], card.tags.map { _1[:label] }
    assert_equal [ "Ticked It" ], names(tags: %w[group_lessons], now: NOW + 3.days), "once the class is over only the ticked tag counts"
  end

  test "a coach who took themselves out is in no list, and neither are their classes or sports" do
    coach = make_coach("Gone Quiet", rates: { "Padel" => 9000 })
    make_class(coach, "Clinic", sport: "Padel")
    assert_equal [ 1, 1 ], [ Explore::Classes.call(nil).size, Explore::Sports.call.size ]

    coach.update!(in_find_a_coach: false)
    assert_empty names
    assert_empty Explore::Classes.call(nil)
    assert_empty Explore::Sports.call
  end

  test "with an area the nearest comes first, with the distance, and a coach with no position last" do
    kallang = make_coach("Kallang Coach", place: :kallang, verified: true)
    farrer = make_coach("Farrer Coach", place: :farrer)
    nowhere = make_coach("Nowhere Coach", verified: true)

    # Farrer Park is near Novena; Kallang is nearer Geylang.
    assert_equal [ farrer, kallang, nowhere ].map { _1.user.name }, names(area: "novena")
    assert_equal [ kallang, farrer, nowhere ].map { _1.user.name }, names(area: "geylang")

    cards = search(area: "geylang").cards
    assert_equal [ 2, 5, nil ], cards.map(&:distance_km)
    assert_equal [ "About 2 km from Geylang", "About 5 km from Geylang", nil ], cards.map(&:distance_line)
  end

  test "under 1 km reads as such" do
    make_coach("Close Coach", place: :farrer)
    card = search(area: "novena").cards.sole
    assert_equal 1, card.distance_km
    # A point about 445 m from Novena's area centre.
    coach = CoachProfile.find_by!(slug: "close-coach")
    coach.trips_start_place.update!(latitude: 1.3204, longitude: 103.8478)
    assert_equal [ 0, "Under 1 km from Novena" ], search(area: "novena").cards.sole.to_h.values_at(:distance_km, :distance_line)
  end

  test "a position Google no longer allows counts as none" do
    make_coach("Stale Coach", place: :kallang, fetched_at: NOW - 31.days)
    make_coach("Fresh Coach", place: :farrer)
    assert_equal [ "Fresh Coach", "Stale Coach" ], names(area: "geylang")
    assert_equal [ 5, nil ], search(area: "geylang").cards.map(&:distance_km)
  end

  test "an area that isn't on the list counts as anywhere" do
    make_coach("A Coach", place: :kallang)
    assert_nil search(area: "atlantis").cards.sole.distance_km
  end

  test "without an area verified coaches come first, then the rest, in an order that holds for the day" do
    coaches = (1..8).map { |n| make_coach("Coach #{n}", verified: n.even?) }
    first_day = names
    assert_equal [ true ] * 4 + [ false ] * 4, search.cards.map { _1.badge.present? }
    assert_equal coaches.size, first_day.size

    travel_to(t("2026-12-14 00:00")) { assert_equal first_day, Explore::Search.call(now: Time.current).cards.map(&:name) }
    travel_to(t("2026-12-14 23:59")) { assert_equal first_day, Explore::Search.call(now: Time.current).cards.map(&:name) }
    other_days = (15..24).map { |d| Explore::Search.call(now: t("2026-12-#{d} 12:00")).cards.map(&:name) }
    assert other_days.any? { _1 != first_day }, "the order changes from one day to the next"
    assert other_days.all? { |list| list.first(4).all? { |n| n.delete_prefix("Coach ").to_i.even? } }, "verified stay first every day"
  end

  test "the order doesn't depend on who asks or on the ratings: two calls in a day agree" do
    5.times { make_coach("Coach #{_1}") }
    assert_equal names, Explore::Search.call(now: NOW + 5.hours).cards.map(&:name)
  end

  test "twenty a page, the pages don't overlap and don't change inside a day" do
    45.times { make_coach("Coach #{format('%02d', _1)}") }
    pages = (1..3).map { search(page: _1) }

    assert_equal [ 20, 20, 5 ], pages.map { _1.cards.size }
    assert_equal [ true, true, false ], pages.map(&:more)
    all = pages.flat_map { |page| page.cards.map(&:name) }
    assert_equal 45, all.uniq.size
    assert_equal all, (1..3).flat_map { |n| Explore::Search.call(now: NOW + 3.hours, page: n).cards.map(&:name) }
    assert_equal [ 1, 1 ], [ search(page: 0).page, search(page: "junk").page ]
    assert_empty search(page: 4).cards
  end

  # Slice 11, piece 5.
  test "each card carries its coach's rating, read for the whole page in one query of the reviews" do
    review_queries = lambda do
      found = 0
      counter = ->(*, payload) { found += 1 if payload[:sql].include?('"reviews"') && !payload[:cached] && payload[:name] != "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { search }
      found
    end
    coaches = 2.times.map { make_coach("Coach #{_1}") }
    assert_equal 1, review_queries.call
    coaches += 3.times.map { make_coach("Coach #{_1 + 2}") }
    coaches.each_with_index do |coach, n|
      (n + 1).times { Review.create!(coach_profile: coach, author: User.create!(name: "Ana Lim", email: "#{SecureRandom.hex(6)}@example.sg", roles: []), stars: 4) }
    end
    assert_equal 1, review_queries.call, "five coaches with reviews, still one query"
    assert_equal({ "Coach 0" => "4.0 (1 review)", "Coach 1" => "4.0 (2 reviews)", "Coach 2" => "4.0 (3 reviews)",
                   "Coach 3" => "4.0 (4 reviews)", "Coach 4" => "4.0 (5 reviews)" },
                 search.cards.to_h { [ _1.name, _1.rating.line ] })
  end

  test "listing more coaches reads the database no more often" do
    queries = lambda do
      found = 0
      counter = ->(*, payload) { found += 1 unless payload[:cached] || payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { search; Explore::Sports.call(now: NOW) }
      found
    end
    2.times { make_coach("Coach #{_1}", verified: true) }
    few = queries.call
    4.times { make_coach("Coach #{_1 + 2}", verified: true) }
    assert_equal few, queries.call
  end

  test "a card never gives where the trips start" do
    make_coach("Placed", place: :kallang)
    card = search(area: "geylang").cards.sole
    text = card.to_h.to_s
    assert_no_match(/Kallang|1\.30|103\.87|ChIJ/, text)
  end
end
