require "test_helper"
require_relative "admin_test_helper"

# The staff list (spec, "Admin panel sign-in", Decided 8 Dec 2026): staff add and remove each other
# by email; only @hicoach.app addresses; nobody removes themselves.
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

  test "nobody can remove themselves" do
    mine = StaffMember.active.find_by!(user: @sam)
    delete "/admin/staff/#{mine.id}"
    assert_equal "You can't remove yourself.", flash[:alert]
    assert_nil mine.reload.removed_at
  end
end
