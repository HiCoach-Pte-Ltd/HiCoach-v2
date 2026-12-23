require "test_helper"
require_relative "admin_test_helper"

# The panel worked with the keyboard. Moving the focus runs only in a browser; these hold what it needs from the page.
class AdminKeyboardTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { sign_in_staff }

  test "the first stop on a page leads past the bar to its content" do
    get "/admin/students"
    assert_equal [ "#main", "Skip to content" ], css_select("body a").first.then { [ _1["href"], _1.text ] }
    assert_select "main#main"
  end

  test "what came of an action, done or refused, can take the focus, and the section it goes back to is on the page" do
    coach = coach_profiles(:daniel)
    { "Seen on a call" => "[data-said][role=status]", " " => "[data-said][role=alert]" }.each do |note, message|
      post admin_coach_penalty_points_path(coach), params: { note: note }
      assert_redirected_to admin_coach_path(coach, anchor: "points")
      follow_redirect!
      assert_select "main #{message}[tabindex='-1']", 1
      assert_select "#points", 1
    end
    get admin_coach_path(coach)
    assert_select "[data-said]", 0
  end
end
