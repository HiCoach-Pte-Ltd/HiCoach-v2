require "test_helper"
require_relative "admin_test_helper"

# HiCoach's own figures for a month, for staff who approve payouts (Q20).
class AdminMonthTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { travel_to t("2026-12-12 08:45") }

  test "staff who don't approve payouts read who to ask, get no file, and see no link" do
    sign_in_staff
    get admin_month_path
    assert_response :forbidden
    assert_includes response.body, "Only staff named to approve payouts can read HiCoach's figures."
    assert_no_match(/Fees HiCoach earned/, response.body)
    assert_select "nav a", text: "Month", count: 0
    get admin_month_path(format: :csv)
    assert_response :forbidden
    assert_no_match(/Fees/, response.body)
  end

  test "an approver reads this month so far, opens another, and downloads the file" do
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 70_000, payout: "upfront")
    PackagePurchase.create!(package: package, coach_profile: coach_profiles(:daniel), sport: sports(:tennis), payer: users(:sarah_koh), hours: 10, price_cents: 70_000,
                            charged_cents: 70_000, expiry_weeks: 20, payout: "upfront", status: "paid", paid_at: t("2026-10-20 10:00"), created_at: t("2026-10-20 10:00"), intent_id: "int_oct")
    sign_in_approver
    get admin_month_path
    assert_response :ok
    assert_select "h1", "December 2026"
    assert_includes response.body, "this is so far"
    assert_select "nav a[aria-current=page]", text: "Month"
    assert_select "a[href='#{admin_month_path(month: "2026-11")}']"
    get admin_month_path(month: "2026-10")
    assert_select "h1", "October 2026"
    assert_select "tr", text: /Students paid\s*700.00/
    # No month before the first one, or after this one; and nothing typed in the address breaks it.
    [ [ "2020-01", "October 2026" ], [ "2030-01", "December 2026" ], [ "2026-13", "December 2026" ], [ "x", "December 2026" ] ].each do |typed, title|
      get admin_month_path(month: typed)
      assert_select "h1", title
    end
    get admin_month_path(format: :csv, month: "2026-10")
    assert_equal "text/csv", response.media_type
    assert_match(/filename="hicoach-2026-10.csv"/, response.headers["Content-Disposition"])
    assert_includes response.body, %("2026-10","What moved at Airwallex","Students paid","700.00")
  end

  test "figures that can't be used yet say so before the file and the figures" do
    sign_in_approver
    missing = [ MoneyMove::Missing.new("CardPayment", SecureRandom.uuid, 8000) ]
    MoneyMove.stub(:missing, missing) { get admin_month_path }
    warning = response.body.index("S$80 that moved isn&#39;t counted yet")
    assert_operator warning, :<, response.body.index("Download the file")
    assert_no_match(/agree to the cent/, response.body)
  end
end
