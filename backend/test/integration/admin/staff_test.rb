require "test_helper"
require_relative "admin_test_helper"

# The staff list (spec, "Admin panel sign-in", Decided 8 Dec 2026): staff add and remove each other
# by email; only @hicoach.app addresses; nobody removes themselves. Who approves payouts (Decided,
# Joshua, 9 Dec 2026): only someone who does can name another.
class AdminStaffTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { @sam = sign_in_staff("sam@hicoach.app") }

  test "the list shows who is on it" do
    get "/admin/staff"
    assert_response :ok
    assert_includes response.body, "sam@hicoach.app"
    assert_includes response.body, "Sam Staff"
  end

  test "adding a colleague lets them sign in" do
    post "/admin/staff", params: { email: " Lee@HiCoach.app " }
    assert_redirected_to "/admin/staff"
    assert_equal "lee@hicoach.app can now sign in.", flash[:notice]
    staff = StaffMember.active.find_by!(email: "lee@hicoach.app")
    assert_equal @sam, staff.added_by

    delete "/admin/sign_in"
    google_sign_in(staff_claims("lee@hicoach.app", name: "Lee Staff"))
    assert_response :ok
  end

  test "an address outside hicoach.app, or one already on the list, is refused" do
    post "/admin/staff", params: { email: "lee@gmail.com" }
    assert_equal "Add a @hicoach.app email.", flash[:alert]
    post "/admin/staff", params: { email: " SAM@hicoach.app" }
    assert_equal "sam@hicoach.app is already on the staff list.", flash[:alert]
    assert_equal 1, StaffMember.active.count
  end

  test "removing someone keeps their row and records who removed them; they can be added again" do
    lee = StaffMember.create!(email: "lee@hicoach.app", added_by: @sam)
    travel_to(t("2026-12-12 10:00")) { delete "/admin/staff/#{lee.id}" }
    assert_equal "lee@hicoach.app can no longer sign in.", flash[:notice]
    lee.reload
    assert_equal t("2026-12-12 10:00"), lee.removed_at
    assert_equal @sam, lee.removed_by

    google_sign_in(staff_claims("lee@hicoach.app"))
    assert_response :unprocessable_entity

    sign_in_staff("sam@hicoach.app")
    post "/admin/staff", params: { email: "lee@hicoach.app" }
    assert_equal 1, StaffMember.active.where(email: "lee@hicoach.app").count
  end

  test "only someone who approves payouts can name another, and nobody takes it from themselves" do
    lee = StaffMember.create!(email: "lee@hicoach.app", added_by: @sam)
    mine = StaffMember.active.find_by!(user: @sam)

    # Sam isn't named: the page says so and offers no button, and asking anyway is refused.
    get "/admin/staff"
    assert_includes response.body, "you aren't one of them"
    assert_not_includes response.body, "Let them approve"
    post "/admin/staff/#{lee.id}/approver"
    assert_redirected_to "/admin/staff"
    assert_equal "Only someone who approves payouts can change who does.", flash[:alert]
    post "/admin/staff/#{mine.id}/approver"
    assert_equal "Only someone who approves payouts can change who does.", flash[:alert]
    assert_equal [ false, false ], [ lee.reload.approves_payouts, mine.reload.approves_payouts ]

    # Named from the server (bin/rails admin:payout_approver), Sam can name Lee.
    mine.update!(approves_payouts: true)
    get "/admin/staff"
    assert_includes response.body, "Let them approve"
    assert_includes response.body, "Let lee@hicoach.app send payouts, decide disagreements, remove coaches and change the fee?"
    assert_not_includes response.body, "you aren't one of them"
    post "/admin/staff/#{lee.id}/approver"
    assert_equal "lee@hicoach.app can now approve payouts.", flash[:notice]
    assert lee.reload.approves_payouts
    assert_not StaffMember.approves_payouts?(lee.user)

    delete "/admin/staff/#{mine.id}/approver"
    assert_equal "You can't take this from yourself.", flash[:alert]
    assert mine.reload.approves_payouts
    delete "/admin/staff/#{lee.id}/approver"
    assert_equal "lee@hicoach.app can no longer approve payouts.", flash[:notice]
    assert_not lee.reload.approves_payouts
  end

  test "someone who approves payouts is removed only by another who does, and loses it when removed" do
    lee = StaffMember.create!(email: "lee@hicoach.app", added_by: @sam, approves_payouts: true)
    delete "/admin/staff/#{lee.id}"
    assert_equal "lee@hicoach.app approves payouts, so only someone else who does can remove them.", flash[:alert]
    assert_nil lee.reload.removed_at

    StaffMember.active.find_by!(user: @sam).update!(approves_payouts: true)
    delete "/admin/staff/#{lee.id}"
    assert_equal "lee@hicoach.app can no longer sign in.", flash[:notice]
    assert_equal [ true, false ], [ lee.reload.removed?, lee.approves_payouts ]
    post "/admin/staff/#{lee.id}/approver"
    assert_response :not_found
  end

  test "a button for someone already removed goes back to the page and says so" do
    lee = StaffMember.create!(email: "lee@hicoach.app", added_by: @sam)
    from_the_page = { "Referer" => admin_staff_index_url }
    delete "/admin/staff/#{lee.id}", headers: from_the_page
    delete "/admin/staff/#{lee.id}", headers: from_the_page
    assert_redirected_to admin_staff_index_url
    assert_equal "Nothing was done: this isn't there to change any more. Someone may have dealt with it already.", flash[:alert]

    # Another site's page, or no page at all, gets no redirect.
    delete "/admin/staff/#{lee.id}", headers: { "Referer" => "https://example.com/staff" }
    assert_response :not_found
    get "/admin/coaches/#{lee.id}", headers: from_the_page
    assert_response :not_found
  end

  test "nobody can remove themselves" do
    mine = StaffMember.active.find_by!(user: @sam)
    delete "/admin/staff/#{mine.id}"
    assert_equal "You can't remove yourself.", flash[:alert]
    assert_nil mine.reload.removed_at
  end
end
