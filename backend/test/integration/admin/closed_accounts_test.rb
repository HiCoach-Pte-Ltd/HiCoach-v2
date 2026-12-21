require "test_helper"
require_relative "admin_test_helper"

# A coach who closed their own account (Coach::CloseAccount), on their page in the admin panel:
# the page says who closed it and when, and no button there switches it on, off or removes the coach.
class AdminClosedAccountsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def ben = users(:new_coach)
  def coach = coach_profiles(:new_coach)
  def page = CGI.unescapeHTML(response.body)

  setup do
    travel_to(t("2026-12-12 08:45")) { Coach::CloseAccount.new(coach).close!("CLOSE") }
  end

  test "the coach's page says Closed by the coach and the day, with no way to switch it on, off or remove the coach" do
    sign_in_staff
    get admin_coach_path(coach)
    assert_response :ok
    assert_select "h1 .admin-pill-danger", "Closed"
    assert_select "p#account-closed", /\AClosed by the coach on 12 Dec 2026\./
    assert_includes page, "A closed account can't be switched on again here."
    assert_not_includes page, "Switched off"
    assert_select "section#account form", count: 0
    assert_select "section#account button", count: 0
    assert_select "section#removal", count: 0
  end

  test "switching a closed account on or off is refused and changes nothing" do
    sign_in_staff
    refusal = "Ben Ong closed this account, so it can't be switched off or on."

    delete admin_account_switch_path(ben)
    assert_equal refusal, flash[:alert]
    post admin_account_switch_path(ben), params: { reason: "By mistake" }
    assert_equal refusal, flash[:alert]

    assert_equal [ t("2026-12-12 08:45"), nil ], ben.reload.values_at(:closed_at, :switched_off_at)
    assert Identity::Access.refused?(ben)
    assert_empty AccountSwitch.where(user: ben)
  end

  test "removing a closed coach is refused: there is no credit to pay back and nobody to remove" do
    sign_in_approver
    post admin_coach_removal_path(coach), params: { reason: "Asked to leave", confirm: "Ben Ong" }
    assert_equal "Ben Ong closed this account and no student has unused credit, so there is nobody to remove.", flash[:alert]
    assert_nil coach.reload.removed_at
    assert_empty AccountSwitch.where(user: ben)
  end

  # Credit reached a student after the coach closed (a package paid for as the account closed, credit
  # given back after a disagreement): staff can remove the coach, which is how the student is paid back.
  test "a closed coach a student has had credit with since can be removed: the page says why, and the account stays closed" do
    give_credit(users(:sarah_koh), 120, coach_profile: coach, source: "weather")
    sign_in_approver

    get admin_coach_path(coach)
    assert_select "section#removal h2", "Remove this coach"
    assert_select "p#closed-with-credit", /\ABen Ong closed this account, and a student has had credit with them since/
    assert_includes page, "Removing Ben Ong\n      leaves the account closed"
    assert_select "ul#not-paid-back li", "Sarah Koh: 2 h of tennis credit, weather credit."
    assert_select "section#removal form button", "Remove coach and pay students back"

    post admin_coach_removal_path(coach), params: { reason: "Credit came back after closing" }
    assert_nil flash[:alert]
    assert coach.reload.removed_at
    assert_equal [ t("2026-12-12 08:45"), nil ], ben.reload.values_at(:closed_at, :switched_off_at)
    assert_equal %w[removed], AccountSwitch.where(user: ben).pluck(:action)

    get admin_coach_path(coach)
    assert_select "section#removal h2", "Removed"
    assert_includes page, "Ben Ong closed this account, so it can't be switched on again."
    assert_not_includes page, "brings Ben Ong back as a coach"
  end
end
