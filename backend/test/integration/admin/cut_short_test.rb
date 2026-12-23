require "test_helper"
require_relative "admin_test_helper"

# A list that stops at a number of rows says out of how many, and how to reach the rest (AdminListsHelper#cut_short).
class AdminCutShortTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { @sam = sign_in_staff }

  def daniel = coach_profiles(:daniel)
  def hints = css_select(".admin-hint").map { _1.text.squish }

  test "reports dealt with stop at the last ones, say how many there are and open whole" do
    3.times { ProfileReport.create!(coach_profile: daniel, reporter: users(:lisa), reason: "No #{_1}", dealt_with_at: Time.current, dealt_with_by: @sam) }
    get "/admin/profile_reports?view=dealt_with"
    assert_select ".admin-hint", text: /are shown/, count: 0

    stub_const(Admin::ProfileReportsController, :LIST_SIZE, 2) do
      get "/admin/profile_reports?view=dealt_with"
      assert_select "tbody tr", 2
      assert_includes hints, "The last 2 of 3 are shown. Show all"
      get css_select(".admin-hint a").sole["href"]
      assert_select "tbody tr", 3
      assert_select ".admin-hint", text: /are shown/, count: 0
    end
  end

  test "dealt-with review reports open whole too" do
    review = Review.create!(coach_profile: daniel, author: users(:lisa), stars: 1, words: "Late.")
    3.times { ReviewReport.create!(review: review, reporter: users(:daniel), handled_at: Time.current, handled_by: @sam, outcome: "left") }
    stub_const(Admin::ReviewsController, :LIST_SIZE, 2) do
      get "/admin/reviews?view=dealt_with"
      assert_includes hints, "The last 2 of 3 are shown. Show all"
      get css_select(".admin-hint a").sole["href"]
      assert_select "tbody tr", 3
    end
  end

  test "a coach's page shows the last 5 withdrawals, says how many entries the wallet has, and opens every withdrawal" do
    22.times { daniel.withdrawals.create!(amount_cents: 1000, requested_at: _1.weeks.ago, paid_on: _1.weeks.ago.to_date, status: "paid") }
    6.times { CoachEarning.create!(coach_profile: daniel, amount_cents: 100, source: "package_upfront", earned_at: 1.day.ago) }
    get admin_coach_path(daniel)
    assert_select "[aria-label='Withdrawals'] tbody tr", 5
    assert_select "#earnings .admin-hint", /the wallet has #{daniel.coach_earnings.count} entries/

    get css_select("#earnings a").find { _1.text == "All #{daniel.withdrawals.count} withdrawals" }["href"]
    assert_select "[aria-label='Withdrawals'] tbody tr", daniel.withdrawals.count
    assert_select "#earnings a", text: /All \d+ withdrawals/, count: 0
  end

  test "Lately on Payouts says how many payouts are over and can show a whole Sunday" do
    withdrawal = daniel.withdrawals.create!(amount_cents: 1000, requested_at: 1.week.ago, paid_on: 1.week.ago.to_date, status: "paid")
    3.times { withdrawal.payouts.create!(staff: @sam, amount_cents: 1000, recipient_id: "r", bank: "dbs", last4: "4321", request_id: "rq#{_1}", status: "paid", paid_at: 1.day.ago) }
    stub_const(Payouts::List, :FINISHED_SHOWN, 2) do
      get "/admin/payouts"
      assert_select "[aria-label='Payouts lately'] tbody tr", 2
      assert_includes hints, "The last 2 of 3 are shown. Show 300. Every withdrawal of one coach is on the coach's page, under Earnings."
      get "/admin/payouts?lately=most"
      assert_select "[aria-label='Payouts lately'] tbody tr", 3
    end
  end
end
