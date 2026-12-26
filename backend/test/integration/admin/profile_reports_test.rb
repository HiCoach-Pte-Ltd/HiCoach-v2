require "test_helper"
require_relative "admin_test_helper"

# Coaches' profiles students reported, in the admin panel (spec, "Reporting a review or a coach's profile").
class AdminProfileReportsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup do
    travel_to ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 10:00")
    @sam = sign_in_staff
  end

  def report(coach, reason, at:) = ProfileReport.create!(coach_profile: coach_profiles(coach), reporter: users(:lisa), reason: reason, created_at: at)
  def rows = css_select("table.admin-table tbody tr").map { _1.text.squish }

  test "with none waiting, Coaches in the bar opens the list of coaches" do
    get "/admin/coaches"
    assert_select "nav.admin-nav a[href='/admin/coaches']", "Coaches"
    get "/admin/profile_reports"
    assert_select "p.admin-empty", "No reports are waiting."
  end

  test "reports wait oldest first with who sent them and why, and one press moves a report to Dealt with" do
    newer = report(:mei, "Wrong price", at: 1.hour.ago)
    older = report(:daniel, "Not his photo", at: 3.hours.ago)

    get "/admin/profile_reports"
    assert_select "nav.admin-nav a[href='/admin/profile_reports']", "Coaches (2)"
    assert_select "nav.admin-tabs a[href='/admin/coaches']", "All coaches"
    assert_match(/\ADaniel Reyes #{users(:lisa).name} Not his photo Mon 14 Dec 2026, 7:00 am Mark as dealt with\z/, rows.first)
    assert_select "a[href='/admin/coaches/#{coach_profiles(:daniel).id}']", "Daniel Reyes"

    post "/admin/profile_reports/#{older.id}/dealt_with"
    assert_equal "Marked as dealt with.", flash[:notice]
    assert_equal [ @sam, Time.current ], older.reload.values_at(:dealt_with_by_id, :dealt_with_at).then { [ User.find(_1), _2 ] }
    post "/admin/profile_reports/#{older.id}/dealt_with"
    assert_equal "Already dealt with.", flash[:notice]
    assert_nil newer.reload.dealt_with_at

    get "/admin/profile_reports", params: { view: "dealt_with" }
    assert_equal 1, rows.size
    assert_includes rows.first, "Dealt with by #{@sam.name}"

    travel 1.hour
    # Pressed on another list, staff stay on it. The one dealt with last stands first.
    post "/admin/profile_reports/#{newer.id}/dealt_with", headers: { "Referer" => "http://www.example.com/admin/profile_reports?view=dealt_with" }
    assert_redirected_to "/admin/profile_reports?view=dealt_with"
    follow_redirect!
    assert_equal [ "Wrong price", "Not his photo" ], rows.map { _1[/Wrong price|Not his photo/] }
  end

  test "someone on the staff list who sent a report is named with no link, as they have no page" do
    lisa = users(:lisa)
    report(:daniel, "Not his photo", at: 1.hour.ago)
    get "/admin/profile_reports"
    assert_select "a.admin-review-author[href='/admin/students/#{lisa.id}']", lisa.name

    StaffMember.create!(email: "lisa@hicoach.app", user: lisa)
    get "/admin/profile_reports"
    assert_select "a[href='/admin/students/#{lisa.id}']", count: 0
    assert_includes rows.first, lisa.name
  end
end
