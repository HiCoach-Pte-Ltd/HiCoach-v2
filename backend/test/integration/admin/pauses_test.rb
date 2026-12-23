require "test_helper"
require_relative "admin_test_helper"

# "Close HiCoach" (Admin::Pauses, Paused).
class AdminPausesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  test "an approver closes HiCoach, changes how, and opens it; each time is on record" do
    sam = sign_in_approver
    post "/admin/pauses", params: { reason: " The move ", sign_in_shut: "1", let_in: "Lisa@Example.com\n joshua@example.com" }
    assert_redirected_to "/admin/pauses"
    pause = Pause.standing.sole
    assert_equal [ "The move", true, false, %w[lisa@example.com joshua@example.com], sam ],
                 [ pause.reason, pause.sign_in_shut, pause.cards_stopped, pause.let_in_emails, pause.started_by ]

    get "/admin/coaches"
    assert_select ".admin-flash", /HiCoach has been closed since/

    post "/admin/pauses", params: { reason: "Wrong amounts", cards_stopped: "1" }
    assert_equal [ "Wrong amounts", false, true, [] ], Pause.standing.sole.then { [ _1.reason, _1.sign_in_shut, _1.cards_stopped, _1.let_in_emails ] }

    delete "/admin/pauses/standing"
    assert_equal "HiCoach is open.", flash[:notice]
    assert_not Paused.on?
    get "/admin/pauses"
    assert_select "tbody tr", 2
    assert_select "tbody td", "Nothing new, no card held or charged"

    delete "/admin/pauses/standing"
    assert_equal "HiCoach is open already.", flash[:alert]
  end

  test "no reason, or an address that isn't one, closes nothing and keeps what was typed" do
    sign_in_approver
    post "/admin/pauses", params: { reason: " ", let_in: "lisa@example.com" }
    assert_response :unprocessable_entity
    assert_select "[data-refused]", "Write why HiCoach is closed."
    assert_select "textarea[name=let_in]", "lisa@example.com"

    post "/admin/pauses", params: { reason: "The move", let_in: "lisa" }
    assert_select "[data-refused]", %("lisa" isn't an email address.)
    assert_not Pause.exists?
  end

  test "staff who don't approve payouts read the page and can neither close nor open" do
    sign_in_staff
    post "/admin/pauses", params: { reason: "A fault" }
    assert_select "[data-refused]", "Only staff who approve payouts can close or open HiCoach."
    assert_not Pause.exists?

    Pause.create!(reason: "A fault", started_at: Time.current)
    delete "/admin/pauses/standing"
    assert Paused.on?
    get "/admin/pauses"
    assert_select "form[action^='/admin/pauses']", count: 0
  end
end
