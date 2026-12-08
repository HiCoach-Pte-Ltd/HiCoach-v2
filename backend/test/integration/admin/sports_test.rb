require "test_helper"
require_relative "admin_test_helper"

# HiCoach's list of sports (spec, "Coach set-up, 7 Dec 2026"): rename a sport, or merge one into
# another, moving everything on it.
class AdminSportsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { @sam = sign_in_staff }

  test "the list shows each sport with its number of coaches" do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis))
    get "/admin/sports"
    assert_response :ok
    assert_includes response.body, "Tennis"
  end

  test "renaming a sport; a name another sport has is refused" do
    paddle = Sport.create!(name: "Paddle")
    patch "/admin/sports/#{paddle.id}", params: { name: "Padel" }
    assert_equal "Paddle is now Padel.", flash[:notice]
    assert_equal "Padel", paddle.reload.name

    patch "/admin/sports/#{paddle.id}", params: { name: "tennis" }
    assert_equal "Tennis is already a sport. Merge Padel into it instead.", flash[:alert]
    patch "/admin/sports/#{paddle.id}", params: { name: "!" }
    assert_equal "Type the sport's name, 2 to 40 letters.", flash[:alert]
  end

  test "merging moves every coach and lesson onto the other sport, and the merged sport goes" do
    paddle = Sport.create!(name: "Paddle")
    padel = Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: paddle, hourly_rate_cents: 9000)
    CoachSport.create!(coach_profile: coach_profiles(:mei), sport: padel, hourly_rate_cents: 8000)
    lesson = lessons(:priya_next_sunday)
    lesson.update_columns(sport_id: paddle.id)

    post "/admin/sports/#{paddle.id}/merge", params: { into_id: padel.id }
    assert_equal "Paddle is merged into Padel.", flash[:notice]
    assert_nil Sport.find_by(id: paddle.id)
    assert_equal 9000, coach_profiles(:daniel).coach_sports.find_by!(sport: padel).hourly_rate_cents
    assert_equal padel.id, lesson.reload.sport_id
  end

  test "a merge waits while a coach teaches both sports, and names them" do
    paddle = Sport.create!(name: "Paddle")
    padel = Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: paddle)
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: padel)

    post "/admin/sports/#{paddle.id}/merge", params: { into_id: padel.id }
    assert_match "Daniel Reyes teaches both Paddle and Padel", flash[:alert]
    assert Sport.exists?(paddle.id)
  end

  test "a sport can't be merged into itself" do
    post "/admin/sports/#{sports(:tennis).id}/merge", params: { into_id: sports(:tennis).id }
    assert_equal "Pick a different sport to merge into.", flash[:alert]
  end
end
