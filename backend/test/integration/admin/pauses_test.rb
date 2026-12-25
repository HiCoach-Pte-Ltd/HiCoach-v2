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
    get "/admin/pauses"
    assert_select "dt:contains('What is shut') + dd", "Anything new, signing in"

    post "/admin/pauses", params: { reason: "Wrong amounts", cards_stopped: "1" }
    assert_equal [ "Wrong amounts", false, true, [] ], Pause.standing.sole.then { [ _1.reason, _1.sign_in_shut, _1.cards_stopped, _1.let_in_emails ] }

    delete "/admin/pauses/standing"
    assert_equal "HiCoach is open.", flash[:notice]
    assert_not Paused.on?
    get "/admin/pauses"
    assert_select "tbody tr", 2
    assert_select "tbody td", "Anything new, card holds and charges"

    delete "/admin/pauses/standing"
    assert_equal "HiCoach is open already.", flash[:alert]
  end

  test "an email no account has is named and still let in" do
    sam = sign_in_approver
    users(:james_wu).update!(closed_at: Time.current)
    post "/admin/pauses", params: { reason: "The move", let_in: [ users(:lisa).email.upcase, sam.email, "lissa@example.com", users(:james_wu).email ].join("\n") }
    get "/admin/pauses"
    assert_select "#pause-now ~ .admin-note", "No account has lissa@example.com or #{users(:james_wu).email}. Check the spelling, unless they are about to join with it."
    assert_includes Pause.standing.sole.let_in_emails, "lissa@example.com"

    post "/admin/pauses", params: { reason: "The move", let_in: users(:lisa).email }
    get "/admin/pauses"
    assert_select "#pause-now ~ .admin-note", 0
  end

  test "whoever stops the cards is told first how many lessons that leaves waiting" do
    give_card(users(:sarah_koh))
    booked = ->(at) { create_confirmed(learner: :sarah_koh, starts_at: t(at), ends_at: t(at) + 1.hour) }
    travel_to(t("2026-12-14 12:00")) do
      sign_in_approver
      # Ends within the day; its last moment passes within the day; due for a hold only; and too far off for one.
      [ "2026-12-14 15:00", "2026-12-16 09:00", "2026-12-21 09:00", "2026-12-21 13:00" ].each(&booked)
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-14 17:00"), ends_at: t("2026-12-14 18:00"), reserved_credit_minutes: 60)
      with_payments { get "/admin/pauses" }
      said = "3 would wait for a hold, 2 of them past the last moment for it, and 1 would end and wait for the charge."
      assert_select "#pause-waiting", /#{said}/
      assert_includes css_select("form.admin-stack-form").sole["onsubmit"], said
    end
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
