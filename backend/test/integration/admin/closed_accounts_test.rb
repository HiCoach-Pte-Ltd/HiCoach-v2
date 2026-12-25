require "test_helper"
require_relative "admin_test_helper"

# A person who closed their own account (Identity::CloseAccount), on their page in the admin panel:
# the page says who closed it and when, and no button there switches it on, off or removes the coach.
class AdminClosedAccountsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def ben = users(:new_coach)
  def coach = coach_profiles(:new_coach)
  def page = CGI.unescapeHTML(response.body)

  setup do
    travel_to(t("2026-12-12 08:45")) { Identity::CloseAccount.new(ben).close!("CLOSE") }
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
    # Nothing leads to a page that is shut, or waits for a withdrawal that can't be asked for.
    assert_select "a", text: "Booking page", count: 0
    assert_includes page, "No withdrawals."
  end

  # A student or parent who closed their own account (Student::CloseAccount), on their page.
  test "a student's page says Closed, who closed it and the day, what closing did, and has no way to switch it on or off" do
    sarah = users(:sarah_koh)
    travel_to(t("2026-12-12 08:45")) { Identity::CloseAccount.new(sarah).close!("CLOSE") }
    sign_in_staff

    get admin_student_path(sarah)
    assert_response :ok
    assert_select "h1 .admin-pill-danger", "Closed"
    assert_select "p#account-closed", /\AClosed by Sarah Koh on 12 Dec 2026\./
    assert_select "p#closed-student-side", /no lessons to\s+come and nothing owed\..*and the payment records stay\.\s*\z/m
    assert_not_includes page, "saved card"
    assert_not_includes page, "Closed by the coach"
    assert_not_includes page, "Switched off"
    assert_not_includes page, "Signs in with"
    assert_select "section#account form, section#booking form", count: 0

    post admin_account_switch_path(sarah), params: { reason: "By mistake" }
    assert_equal "Sarah Koh's account is closed, so it can't be switched off or on.", flash[:alert]
    assert_nil sarah.reload.switched_off_at
  end

  test "a closed student's page says whether Airwallex has removed their saved card" do
    sarah = users(:sarah_koh)
    card = give_card(sarah)
    # Payments are off here, so Airwallex can't be asked as she closes.
    capture_error_reports { travel_to(t("2026-12-12 08:45")) { Identity::CloseAccount.new(sarah).close!("CLOSE") } }
    sign_in_staff

    get admin_student_path(sarah)
    assert_select "p#closed-student-side", /The saved card isn't removed at Airwallex yet\. HiCoach tries again every hour, and never charges it\./

    with_payments { Identity::CloseAccount.sweep(now: t("2026-12-12 09:05")) }
    assert_equal "disabled", card.reload.status
    get admin_student_path(sarah)
    assert_select "p#closed-student-side", /The saved card was removed at Airwallex\./
    assert_not_includes page, "isn't removed"
  end

  test "a lesson that HiCoach decides to charge after the student has closed is on their page, and HiCoach can pay the coach" do
    sarah = users(:sarah_koh)
    taught = Lesson.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:sarah_koh), payer: sarah,
                            starts_at: t("2026-12-09 07:00"), ends_at: t("2026-12-09 08:00"), status: "cancelled", created_via: "student_booking",
                            rate_cents: 8000, cancellation_window_hours: 24)
    travel_to(t("2026-12-12 08:45")) { Identity::CloseAccount.new(sarah).close!("CLOSE") }
    taught.update!(status: "confirmed")
    travel_to t("2026-12-12 09:00")
    with_payments do
      sign_in_approver
      get admin_student_path(sarah)
      assert_select "table#not-charged tbody tr", count: 1
      assert_select "table#not-charged button", "HiCoach pays Daniel"
      assert_includes page.squish, "These aren't charged, because the account is closed. HiCoach can pay the coach instead: Sarah Koh still owes the full amount."
      assert_not_includes page, "Once it is switched on again"
    end
  end

  test "an account HiCoach closed because nobody signed in for 3 years says so" do
    sarah = users(:sarah_koh)
    sarah.update_columns(last_seen_at: t("2023-11-01 09:00"), inactive_told_at: t("2026-11-10 09:00"))
    travel_to(t("2026-12-12 08:45")) { assert Identity::CloseAccount.new(sarah).close_inactive! }
    sign_in_staff
    get admin_student_path(sarah)
    assert_select "p#account-closed", /\AClosed by HiCoach on 12 Dec 2026, because nobody had signed in for 3 years\./
  end

  test "an account HiCoach closed because it had been switched off for 3 years says so, and that its reviews and chats stay hidden" do
    travel_to(t("2026-12-12 08:45")) do
      { users(:sarah_koh) => :admin_student_path, coach => :admin_coach_path }.each do |who, path|
        user = who.is_a?(User) ? who : who.user
        user.update_columns(closed_at: nil, switched_off_at: t("2023-12-01 09:00"))
        assert Identity::CloseAccount.new(user).close_switched_off!
        sign_in_staff
        get public_send(path, who)
        assert_select "p#account-closed", /\AClosed by HiCoach on 12 Dec 2026, because it had been switched off for 3 years\./
        assert_includes page.squish, who.is_a?(User) ? "Reviews they wrote stay hidden." : "Students can't open their chats with the coach."
      end
    end
  end

  test "a login that was a coach and a student reads what closing did to both sides, on the coach's page" do
    sign_in_staff
    get admin_coach_path(coach)
    assert_select "p#closed-student-side", count: 0

    ben.update_columns(roles: %w[coach student])
    get admin_coach_path(coach)
    assert_select "p#account-closed", /\AClosed by the coach on 12 Dec 2026\./
    assert_select "p#closed-student-side", /\AAs a student or parent, they had nothing outstanding/
  end

  test "switching a closed account on or off is refused and changes nothing" do
    sign_in_staff
    refusal = "Ben Ong's account is closed, so it can't be switched off or on."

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
    assert_equal "Ben Ong's account is closed and no student has unused credit, so there is nobody to remove.", flash[:alert]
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
    assert_select "p#closed-with-credit", /\ABen Ong's account is closed, and a student has had credit with them since/
    assert_includes page, "Removing Ben Ong\n      leaves the account closed"
    assert_select "ul#not-paid-back li", "Sarah Koh: 2 h of tennis credit, weather credit."
    assert_select "section#removal form button", "Remove coach", "the credit has no price, so no money goes back"
    assert_not_includes page, "Money sent back"
    assert_not_includes page, "what goes back"

    post admin_coach_removal_path(coach), params: { reason: "Credit came back after closing" }
    assert_nil flash[:alert]
    assert coach.reload.removed_at
    assert_equal [ t("2026-12-12 08:45"), nil ], ben.reload.values_at(:closed_at, :switched_off_at)
    assert_equal %w[removed], AccountSwitch.where(user: ben).pluck(:action)

    get admin_coach_path(coach)
    assert_select "section#removal h2", "Removed"
    assert_includes page, "Ben Ong's account is closed, so it can't be switched on again."
    assert_not_includes page, "brings Ben Ong back as a coach"
  end
end
