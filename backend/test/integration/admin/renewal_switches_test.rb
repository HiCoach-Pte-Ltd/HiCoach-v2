require "test_helper"
require_relative "admin_test_helper"

# "Renewals" (Admin::RenewalSwitches, RenewalSwitch).
class AdminRenewalSwitchesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  PAGE = "/admin/renewal_switches".freeze

  setup { RenewalSwitch.delete_all }

  test "with no row it is off; an approver turns it on, saying what Airwallex agreed to, and off again; each time is on record" do
    assert_not RenewalSwitch.on?
    sam = sign_in_approver
    get PAGE
    assert_select "#renewals-now", "Off now"

    post PAGE, params: { reason: " " }
    assert_equal "Write what Airwallex agreed to, and when.", flash[:alert]
    assert_not RenewalSwitch.on?
    long = "Their email. " * 100
    post PAGE, params: { reason: long }
    assert_equal long, css_select("textarea[name=reason]").sole.text

    post PAGE, params: { reason: " Their email of 4 Jan " }
    assert_equal "Automatic renewal is on.", flash[:notice]
    assert_equal [ "Their email of 4 Jan", sam ], RenewalSwitch.standing.sole.then { [ _1.reason, _1.started_by ] }
    post PAGE, params: { reason: "Again" }
    assert_equal "Automatic renewal is on already.", flash[:alert]
    get PAGE
    assert_select "#renewals-now", "On now"
    assert_select "dt:contains('What Airwallex agreed to') + dd", "Their email of 4 Jan"

    delete "#{PAGE}/standing"
    assert_equal "Automatic renewal is off.", flash[:notice]
    assert_not RenewalSwitch.on?
    get PAGE
    assert_select "tbody tr", 1
    delete "#{PAGE}/standing"
    assert_equal "Automatic renewal is off already.", flash[:alert]

    travel 1.hour
    post PAGE, params: { reason: "Their email of 6 Jan" }
    delete "#{PAGE}/standing"
    get PAGE
    assert_equal [ "Their email of 6 Jan", "Their email of 4 Jan" ], css_select("tbody td:nth-child(3)").map(&:text), "the last time first"
  end

  test "staff who don't approve payouts read it and can't change it" do
    StaffMember.create!(email: "joan@hicoach.app", approves_payouts: true)
    sign_in_staff
    get PAGE
    assert_response :ok
    assert_select "form[action^='#{PAGE}']", 0
    assert_select ".admin-hint", /Only staff who approve payouts can turn it on or off\. Ask .*joan@hicoach\.app/
    post PAGE, params: { reason: "Agreed" }
    assert_equal "Only staff who approve payouts can turn automatic renewal on or off.", flash[:alert]
    assert_not RenewalSwitch.on?
    RenewalSwitch.create!(reason: "Agreed", started_at: Time.current)
    delete "#{PAGE}/standing"
    assert RenewalSwitch.on?
  end

  test "it says how many packages would renew once it is on" do
    lisa = users(:lisa)
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 95_500)
    RenewalSwitch.create!(reason: "Agreed", started_at: Time.current)
    Packages::Buy.new(PackageLink.create!(coach_profile: package.coach_profile, package: package), lisa, now: Time.current).call
    RenewalSwitch.delete_all
    sign_in_approver
    get PAGE
    assert_select ".admin-hint", /1 package was bought with "Renew automatically" ticked and has more than an hour of credit left. Turned on, it renews after that hour, but not/
  end
end
