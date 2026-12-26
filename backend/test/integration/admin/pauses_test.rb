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
    assert_equal [ "Wrong amounts", "The move" ], css_select("tbody tr").map { _1.text[/Wrong amounts|The move/] }, "the last time first"
    assert_select "tbody td", "Anything new, card holds and charges"

    delete "/admin/pauses/standing"
    assert_equal "HiCoach is open already.", flash[:alert]
  end

  test "a page from before a colleague closed, changed or opened HiCoach changes nothing, and says how it is now" do
    travel_to t("2026-12-14 12:00")
    sign_in_approver
    get "/admin/pauses"
    older = css_select("form.admin-stack-form").sole["action"]
    post older, params: { reason: "Wrong amounts", cards_stopped: "1", let_in: "lisa@example.com" }
    standing = Pause.standing.sole

    sign_in_approver("kim@hicoach.app", name: "Kim Staff")
    post older, params: { reason: "Something is wrong" }
    follow_redirect!
    now = "Nothing was done: Sam Staff changed this on Mon 14 Dec 2026, 12:00 pm, after you opened it. HiCoach is closed now. What is shut: Anything new, card holds and charges."
    assert_select "[data-refused]", text: now
    assert_equal standing, Pause.standing.sole
    assert_select "input[name=cards_stopped][checked]"
    assert_select "textarea[name=reason]", "Wrong amounts"
    # The form now is another one for the page's script, which puts back what was typed in the same form.
    form, open = css_select("form.admin-stack-form").sole["action"], css_select("form.button_to[action='/admin/pauses/standing'] input[name=seen]").sole["value"]
    assert_not_equal older, form

    travel_to t("2026-12-14 12:05")
    post form, params: { reason: "Wrong amounts", cards_stopped: "1", sign_in_shut: "1" }
    delete "/admin/pauses/standing", params: { seen: open }
    assert_match(/Kim Staff changed this on Mon 14 Dec 2026, 12:05 pm.* What is shut: Anything new, signing in, card holds and charges\.\z/, flash[:alert])
    assert Paused.cards_stopped?

    get "/admin/pauses"
    form = css_select("form.admin-stack-form").sole["action"]
    delete "/admin/pauses/standing", params: { seen: Pause.standing.sole.id }
    assert_not Paused.on?
    post form, params: { reason: "Wrong amounts" }
    assert_equal "Nothing was done: Kim Staff changed this on Mon 14 Dec 2026, 12:05 pm, after you opened it. HiCoach is open now.", flash[:alert]
    assert_not Paused.on?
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
      assert_includes css_select("form.admin-stack-form [name=cards_stopped]").sole["data-ask-ticked"], said
    end
  end

  test "no reason, or an address that isn't one, closes nothing and keeps what was typed" do
    sign_in_approver
    post "/admin/pauses", params: { reason: " ", let_in: "lisa@example.com" }
    assert_response :unprocessable_entity
    assert_select "[data-refused]", "Write why HiCoach is closed."
    assert_select "textarea[name=let_in]", "lisa@example.com"

    post "/admin/pauses", params: { reason: "The move", let_in: "lisa", cards_stopped: "1" }
    assert_select "[data-refused]", %("lisa" isn't an email address.)
    assert_equal [ "cards_stopped" ], css_select("form.admin-stack-form [type=checkbox][checked]").map { _1["name"] }
    assert_not Pause.exists?
  end

  test "staff who don't approve payouts read the page and whom to ask, and can neither close nor open" do
    StaffMember.create!(email: "joan@hicoach.app", approves_payouts: true)
    sign_in_staff
    post "/admin/pauses", params: { reason: "A fault" }
    assert_select "[data-refused]", "Only staff who approve payouts can close or open HiCoach."
    assert_not Pause.exists?

    Pause.create!(reason: "A fault", started_at: Time.current)
    delete "/admin/pauses/standing"
    assert Paused.on?
    get "/admin/pauses"
    assert_select "form[action^='/admin/pauses']", count: 0
    assert_select ".admin-hint", /Only staff who approve payouts can close or open HiCoach\. Ask .*joan@hicoach\.app/
  end
end
