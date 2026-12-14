require "test_helper"
require Rails.root.join("test/support/explore_world")

# Favourite coaches (spec, "Find a coach, 14 Dec 2026"; slice 11, piece 7 and gap choice 12): adding, removing
# and who shows in "Your favourites". The fixture coaches have no rate, so the tests make the coaches they need.
class FavouritesTest < ActiveSupport::TestCase
  include ExploreWorld

  setup { travel_to(t("2026-12-14 10:00")) }

  def lisa = users(:lisa)
  def add(coach, user: lisa) = Favourites::Add.call(user: user, coach: coach)
  def shown(user = lisa) = Favourites::For.coaches(user).map { _1.user.name }

  test "adding twice keeps one favourite, and removing twice is fine" do
    ada = make_coach("Ada Low")
    first = add(ada)
    assert_equal first, add(ada)
    assert_equal 1, Favourite.where(user: lisa, coach_profile: ada).count

    assert Favourites::Remove.call(user: lisa, coach: ada)
    assert_not Favourites::Remove.call(user: lisa, coach: ada)
    assert_empty Favourite.all
  end

  test "the list is the login's own favourites, by name" do
    ben = make_coach("Ben Ong")
    ada = make_coach("Ada Low")
    cara = make_coach("Cara Tan")
    add(ben)
    add(ada)
    add(cara, user: users(:marcus))

    assert_equal [ "Ada Low", "Ben Ong" ], shown
    assert_equal [ "Cara Tan" ], shown(users(:marcus))
    assert_empty shown(users(:priya))
    assert_empty Favourites::For.coaches(nil)
  end

  test "a coach hidden from Find a coach for penalty points stays in the favourites, and can still be added" do
    ada = make_coach("Ada Low")
    ben = make_coach("Ben Ong")
    add(ada)
    give_points(ada, 5)
    give_points(ben, 5)
    assert ada.reload.hidden_from_search?(Time.current)
    assert_not_includes Explore::Listed.coaches.map(&:id), ada.id

    add(ben)
    assert_equal [ "Ada Low", "Ben Ong" ], shown
  end

  test "a switched-off coach leaves the favourites and comes back once switched on again" do
    ada = make_coach("Ada Low")
    add(ada)
    ada.user.update_columns(switched_off_at: Time.current)
    assert_empty shown
    assert_raises(Favourites::Add::Gone) { add(ada) }
    assert_equal 1, Favourite.count, "the row stays"

    ada.user.update_columns(switched_off_at: nil)
    assert_equal [ "Ada Low" ], shown
  end

  test "a coach who can't be booked for now leaves the list, and can't be added" do
    ada = make_coach("Ada Low")
    add(ada)
    ada.weekly_availabilities.delete_all
    assert_empty shown
    assert_raises(Favourites::Add::Gone) { add(ada) }
    assert_raises(Favourites::Add::Gone) { add(make_coach("No Rate", rates: {})) }
  end

  test "a coach can't add themselves" do
    ada = make_coach("Ada Low")
    assert_raises(Favourites::Add::Gone) { add(ada, user: ada.user) }
    assert_empty Favourite.all
  end

  test "a switched-off login can't add, and can still remove" do
    ada = make_coach("Ada Low")
    add(ada)
    lisa.update_columns(switched_off_at: Time.current)
    assert_raises(Identity::Access::Refused) { add(make_coach("Ben Ong")) }
    assert Favourites::Remove.call(user: lisa, coach: ada)
  end

  test "booking a lesson with a coach doesn't make them a favourite" do
    daniel = coach_profiles(:daniel)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    # The sample week: Daniel's Sun 13 Dec 9:00 am is free (Requests::BookTest).
    travel_to(t("2026-12-12 08:45"))
    Requests::Book.new(users(:marcus), daniel, times: [ t("2026-12-13 09:00") ], now: Time.current).call
    assert Lesson.exists?(payer: users(:marcus), coach_profile: daniel, starts_at: t("2026-12-13 09:00"))
    assert_empty Favourite.all
    assert_empty shown(users(:marcus))
  end

  test "the hearts' names say what pressing them does" do
    assert_equal "Add Daniel Reyes to your favourites", Favourites.heart_label("Daniel Reyes", false)
    assert_equal "Remove Daniel Reyes from your favourites", Favourites.heart_label("Daniel Reyes", true)
  end
end
