require "test_helper"
require_relative "admin_test_helper"

# The admin panel's Fee page (spec, "Changing the fee"): everyone on staff reads it, only the staff who
# approve payouts change the fee or call a change off.
class AdminFeesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include ActiveJob::TestHelper

  setup { travel_to(t("2026-12-22 10:00")) }

  TYPED = { percent: "5", flat: "2", package_flat: "1.00", package_hour: "0.75", starts_on: "2027-01-05" }.freeze

  test "an approver reads the fee, checks a change, saves it, reads it in the list and cancels it" do
    sign_in_approver
    get "/admin/fees"
    assert_response :ok
    assert_select "nav a.is-current", "Fee"
    assert_select "#fee-now + dl", text: /From each payment\s*3\.6% \+ S\$1\s*From a package\s*3\.6% \+ S\$0\.50 \+ S\$0\.50 an hour\s*Lowest card payment\s*S\$1\.04.*Since\s*HiCoach's start/m
    # The boxes hold the fee in force, each with a label, and the start day can't be picked under 14 days.
    assert_select "form[action='/admin/fees/new'][method=get]" do
      assert_select "label", 5
      assert_select "input[name=percent][value='3.6']"
      assert_select "input[name=flat][value='1.00']"
      assert_select "input[name=package_flat][value='0.50']"
      assert_select "input[name=package_hour][value='0.50']"
      assert_select "input[name=starts_on][min='2027-01-05']"
      assert_select "button", "Check the change"
    end
    assert_select "tbody tr", 1
    assert_select "tbody tr", text: /HiCoach's start.*3\.6% \+ S\$1.*None.*The fee HiCoach started with.*In force/m

    # The page to confirm says what changes and for whom, and saves nothing.
    get "/admin/fees/new", params: TYPED
    assert_response :ok
    assert_select "h1", "Check the change"
    assert_select "tr", text: /From each payment\s*3\.6% \+ S\$1\s*5% \+ S\$2/
    assert_select "tr", text: /From a package\s*3\.6% \+ S\$0\.50 \+ S\$0\.50 an hour\s*5% \+ S\$1 \+ S\$0\.75 an hour/
    assert_select "tr", text: /Lowest card payment.*S\$1\.04\s*S\$2\.11/m
    assert_select "tr", text: /S\$80 lesson\s*S\$76\.12\s*S\$74/
    assert_select "tr", text: /10-hour package sold for S\$700\s*S\$669\.30\s*S\$656\.50/
    assert_select "li", text: /Every lesson, class and package booked from Tue 5 Jan 2027 takes the new fee/
    assert_select "li", text: /booked before Tue 5 Jan 2027 keeps the fee it has now/
    assert_select "li", text: /3 coaches get a notice in the app and an email today/
    assert_select "form[action='/admin/fees'][method=post] input[type=hidden][name=percent][value='5']"
    assert_select "a[href*='percent=5'][href*='starts_on=2027-01-05']", text: "Go back and edit", count: 1
    assert_equal 1, Fee.count

    perform_enqueued_jobs { post "/admin/fees", params: TYPED }
    assert_redirected_to "/admin/fees"
    assert_equal "Saved. The fee changes on Tue 5 Jan 2027. Every coach is being told now.", flash[:notice]
    fee = Fees.coming
    get "/admin/fees"
    assert_select "#fee-coming", "Coming on Tue 5 Jan 2027"
    assert_select "#fee-coming + dl", text: /5% \+ S\$2.*5% \+ S\$1 \+ S\$0\.75 an hour.*S\$2\.11.*sam@hicoach\.app, Tue 22 Dec 2026, 10:00 am.*Coaches told in the app\s*3/m
    assert_select "form[action='/admin/fees/new']", count: 0
    assert_select "tbody tr", 2
    assert_select "tbody tr", text: /Tue 5 Jan 2027.*5% \+ S\$2.*3\.6% \+ S\$1.*sam@hicoach\.app, Tue 22 Dec 2026, 10:00 am.*Coming/m
    assert_select "form[action='/admin/fees/#{fee.id}'] button", "Cancel this change"

    travel_to t("2026-12-23 09:00")
    perform_enqueued_jobs { delete "/admin/fees/#{fee.id}" }
    assert_equal "The change for Tue 5 Jan 2027 is cancelled. Every coach is being told now.", flash[:notice]
    assert_equal 3, Notification.where(kind: "fee_change_cancelled").count
    get "/admin/fees"
    assert_select "#fee-coming", count: 0
    assert_select "form[action='/admin/fees/new']"
    assert_select "tbody tr", text: /Tue 5 Jan 2027.*5% \+ S\$2.*Cancelled by sam@hicoach\.app on Wed 23 Dec 2026, 9:00 am/m
    assert_select "tbody tr", text: /HiCoach's start.*In force/m
  end

  test "once a change has started the list says which fee is in force and when the one before ended" do
    sign_in_approver
    post "/admin/fees", params: TYPED
    travel_to t("2027-01-05 08:00")
    sign_in_approver
    get "/admin/fees"
    assert_select "#fee-now + dl", text: /5% \+ S\$2.*S\$2\.11.*Since\s*Tue 5 Jan 2027/m
    assert_select "tbody tr", text: /Tue 5 Jan 2027.*In force/m
    assert_select "tbody tr", text: /HiCoach's start.*Ended Tue 5 Jan 2027/m
    assert_select "form[action='/admin/fees/new'] input[name=percent][value='5']"
  end

  test "a cancelled change ends no fee and is before none, and the latest start day stands first" do
    sign_in_approver
    post "/admin/fees", params: TYPED
    delete "/admin/fees/#{Fees.coming.id}"
    post "/admin/fees", params: TYPED.merge(percent: "4", starts_on: "2027-01-08")
    travel_to t("2027-01-08 09:00")
    sign_in_approver
    get "/admin/fees"
    rows = css_select("[aria-label='Every change to the fee'] tbody tr").map { |row| [ row.at_css("td"), row.at_css("td:nth-child(4) div") || row.at_css("td:nth-child(4)"), row.at_css("td:last-child") ].map { _1.text.squish } }
    assert_equal [ [ "Fri 8 Jan 2027", "3.6% + S$1", "In force" ],
                   [ "Tue 5 Jan 2027", "3.6% + S$1", "Cancelled by sam@hicoach.app on Tue 22 Dec 2026, 10:00 am" ],
                   [ "HiCoach's start", "None", "Ended Fri 8 Jan 2027" ] ], rows
  end

  test "a refused change says why, saves nothing and keeps what was typed in the boxes" do
    sign_in_approver
    get "/admin/fees/new", params: TYPED.merge(starts_on: "2026-12-30")
    assert_equal "The start day is Tue 5 Jan 2027 or later: 14 days from today.", flash[:alert]
    follow_redirect!
    assert_select "[role=alert]", "The start day is Tue 5 Jan 2027 or later: 14 days from today."
    assert_select "input[name=percent][value='5']"
    assert_select "input[name=package_hour][value='0.75']"
    post "/admin/fees", params: TYPED.merge(percent: "25")
    assert_equal "The percentage is from 0 to 20, with up to 2 decimal places, like 3.6.", flash[:alert]
    follow_redirect!
    { percent: "25", flat: "2", package_flat: "1.00", package_hour: "0.75", starts_on: "2027-01-05" }.each { |name, value| assert_select "input[name=#{name}][value='#{value}']", 1 }
    post "/admin/fees", params: TYPED.merge(flat: [ "2" ])
    assert_equal "The amount for each payment is in dollars from 0 to 10, like 1 or 0.50.", flash[:alert]
    assert_equal 1, Fee.count
  end

  test "staff who don't approve payouts read the page and can't change the fee or cancel a change" do
    sam = sign_in_approver
    post "/admin/fees", params: TYPED
    fee = Fees.coming
    StaffMember.find_by!(user: sam).update!(approves_payouts: false)

    get "/admin/fees"
    assert_response :ok
    assert_select "#fee-now + dl", text: /3\.6% \+ S\$1/
    assert_select "#fee-coming", "Coming on Tue 5 Jan 2027"
    assert_select "tbody tr", 2
    assert_select "form", count: 1 # signing out
    assert_select "p", "Only staff named to approve payouts can cancel it."

    delete "/admin/fees/#{fee.id}"
    assert_equal "Only staff named to approve payouts can change the fee.", flash[:alert]
    assert_not fee.reload.cancelled?
    Fees::Change.cancel!(fee, staff: sign_in_approver("ann@hicoach.app", name: "Ann Staff"))
    sign_in_staff("joy@hicoach.app", name: "Joy Staff")
    get "/admin/fees"
    assert_select "p", "Only staff named to approve payouts can change the fee. Ask Ann Staff."
    get "/admin/fees/new", params: TYPED
    assert_equal "Only staff named to approve payouts can change the fee.", flash[:alert]
    post "/admin/fees", params: TYPED
    assert_equal "Only staff named to approve payouts can change the fee.", flash[:alert]
    assert_equal 2, Fee.count
  end

  test "nobody reads the page without signing in to the admin panel" do
    get "/admin/fees"
    assert_redirected_to "/admin/sign_in"
    post "/admin/fees", params: TYPED
    assert_redirected_to "/admin/sign_in"
    assert_equal 1, Fee.count
  end
end
