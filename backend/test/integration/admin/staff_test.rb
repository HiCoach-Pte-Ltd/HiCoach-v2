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

  test "of those removed, the last one stands first" do
    %w[lee kim].each_with_index { |name, i| StaffMember.create!(email: "#{name}@hicoach.app", removed_at: t("2026-12-10 10:00") + i.days, removed_by: @sam) }
    get "/admin/staff"
    assert_equal %w[kim@hicoach.app lee@hicoach.app], css_select("td").map(&:text).grep(/\A(kim|lee)@/)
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

  test "a computer someone was signed in to when they were removed stays signed out once they are added again" do
    travel_to t("2026-12-12 08:45")
    lost, new = Array.new(2) { open_session.extend(AdminTestHelper) }
    lost.sign_in_staff("nora@hicoach.app", name: "Nora Staff")
    sign_in_staff
    delete admin_staff_path(StaffMember.find_by!(email: "nora@hicoach.app"))
    post admin_staff_index_path, params: { email: "nora@hicoach.app" }

    travel 1.hour
    new.google_sign_in(new.staff_claims("nora@hicoach.app", name: "Nora Staff"))
    { new => 200, lost => 302 }.each do |computer, answer|
      computer.get admin_staff_index_path
      assert_equal answer, computer.response.status
    end
  end

  test "only someone who approves payouts can name another, and nobody takes it from themselves" do
    lee = StaffMember.create!(email: "lee@hicoach.app", added_by: @sam)
    mine = StaffMember.active.find_by!(user: @sam)

    # Sam isn't named: the page says so and offers no button, and asking anyway is refused.
    get "/admin/staff"
    assert_includes response.body, "You aren't one of them."
    rules = css_select("#approvers + ul").text.squish
    [ "pay a coach from HiCoach's money", "Mark whether a class was held, and what a coach told HiCoach about the weather", "left-over payments",
      "Record the refund for a bank's enquiry, or end the enquiry",
      "Make a copy of somebody's data", "Move a student's old account to the email they use now",
      "Mark money of the old app as given back", "Close and open HiCoach", "Turn automatic renewal of packages on and off", "switch off another approver's account" ].each { assert_includes rules, _1 }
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
    assert_includes response.body, "Let lee@hicoach.app approve payouts? They can then do all that the top of this page lists."
    assert_not_includes response.body, "You aren't one of them"
    post "/admin/staff/#{lee.id}/approver"
    assert_equal "lee@hicoach.app can now approve payouts.", flash[:notice]
    assert lee.reload.approves_payouts
    assert_not StaffMember.approves_payouts?(lee.user)

    # Taking it away asks first, as giving it does.
    get "/admin/staff"
    assert_select "form[action='/admin/staff/#{lee.id}/approver'][data-ask*='Take away the approval from lee@hicoach.app?']", count: 1

    delete "/admin/staff/#{mine.id}/approver"
    assert_equal "You can't take this from yourself.", flash[:alert]
    assert mine.reload.approves_payouts
    delete "/admin/staff/#{lee.id}/approver"
    assert_equal "lee@hicoach.app can no longer approve payouts.", flash[:notice]
    assert_not lee.reload.approves_payouts
  end

  test "someone who approves payouts is removed only by another who does, and loses it when removed" do
    lee = StaffMember.create!(email: "lee@hicoach.app", added_by: @sam, approves_payouts: true)
    ann = StaffMember.create!(email: "ann@hicoach.app", added_by: @sam)
    get "/admin/staff"
    assert_equal [ 0, 1 ], [ lee, ann ].map { css_select("form[action='/admin/staff/#{_1.id}']").size }
    delete "/admin/staff/#{lee.id}"
    assert_equal "lee@hicoach.app approves payouts, so only someone else who does can remove them.", flash[:alert]
    assert_nil lee.reload.removed_at

    StaffMember.active.find_by!(user: @sam).update!(approves_payouts: true)
    get "/admin/staff"
    assert_select "form[action='/admin/staff/#{lee.id}']", count: 1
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

  test "only the staff list opens the panel: a row taken off it any other way, and an address of another domain, don't" do
    lee = StaffMember.new(email: "lee@elsewhere.example")
    lee.save!(validate: false)
    google_sign_in(staff_claims(lee.email))
    assert_response :unprocessable_entity
    assert_equal "Sign in with your @hicoach.app Google account.", response.parsed_body["error"]
    assert_nil lee.reload.user_id

    get "/admin/staff"
    assert_response :ok
    StaffMember.active.find_by!(user: @sam).update_columns(removed_at: Time.current)
    get "/admin/staff"
    assert_redirected_to "/admin/sign_in"
  end

  test "someone taken off the list in the same moment isn't named to approve payouts" do
    StaffMember.active.find_by!(user: @sam).update!(approves_payouts: true)
    lee = StaffMember.create!(email: "lee@hicoach.app", added_by: @sam, removed_at: Time.current)
    error = assert_raises(Admin::Refused) { Admin::StaffList.new(by: @sam).approves_payouts!(lee, true) }
    assert_equal "lee@hicoach.app is no longer on the staff list.", error.message
    assert_not lee.reload.approves_payouts?
  end

  test "nobody can remove themselves" do
    mine = StaffMember.active.find_by!(user: @sam)
    delete "/admin/staff/#{mine.id}"
    assert_equal "You can't remove yourself.", flash[:alert]
    assert_nil mine.reload.removed_at
  end

  test "what no other page says is listed with who did it, once each" do
    StaffMember.active.find_by!(user: @sam).update!(approves_payouts: true)
    lee = StaffMember.create!(email: "lee@hicoach.app", added_by: @sam)
    2.times { post "/admin/staff/#{lee.id}/approver" }
    2.times { delete "/admin/staff/#{lee.id}/approver" }
    sport = Sport.create!(name: "Paddle")
    patch "/admin/sports/#{sport.id}", params: { name: "Padel" }
    patch "/admin/sports/#{sport.id}", params: { name: "" }
    coach = coach_profiles(:daniel)
    coach.update!(photo_key: "coaches/daniel.jpg")
    2.times { delete "/admin/coaches/#{coach.id}/media/photo" }

    get "/admin/staff"
    assert_equal [ "Let lee@hicoach.app approve payouts", "Removed the photo", "Renamed the sport Paddle to Padel", "Took approving payouts away from lee@hicoach.app" ],
                 css_select("[aria-label='Also done by staff'] tbody tr td:nth-child(3)").map(&:text).sort
    assert_select "[aria-label='Also done by staff'] td", text: "Sam Staff", count: 4
    get "/admin/coaches/#{coach.id}"
    assert_select "#media p", /Removed the photo: Sam Staff, /
  end
end
