require "test_helper"
require_relative "admin_test_helper"

# Staff who don't approve payouts read on the page itself whom to ask (spec, "Who may approve").
class Admin::AskAnApproverTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { @withdrawal = Withdrawal.create!(coach_profile: coach_profiles(:daniel), amount_cents: 5000, requested_at: 2.weeks.ago, paid_on: 1.week.ago, status: "failed") }

  test "each page without the button names who approves, and an approver isn't told to ask" do
    sign_in_approver("wei@hicoach.app", name: "Wei Ling")
    pages = [ admin_payouts_path, admin_unpaid_lessons_path, admin_disagreements_path, admin_promo_codes_path, admin_fees_path, admin_coach_path(coach_profiles(:daniel)) ]
    pages.each { |path| assert_no_match(/Ask Wei/, read(path), path) }

    # Named, and never signed in.
    StaffMember.create!(email: "ann@hicoach.app", approves_payouts: true)
    # Taken off the list: nobody to ask any more.
    StaffMember.create!(email: "old@hicoach.app", approves_payouts: true, removed_at: 1.day.ago)
    sign_in_staff("joy@hicoach.app", name: "Joy Staff")
    pages.each { |path| assert_match(/Only (the )?staff (named to|who) approve payouts can [^.]+\. Ask Wei Ling or ann@hicoach\.app\./, read(path), path) }
  end

  test "while nobody is named, no name is made up" do
    sign_in_staff
    assert_match(/Only staff named to approve payouts can send this list\.$/, read(admin_payouts_path).strip)
  end

  private

  def read(path)
    get path
    assert_response :ok
    css_select("p").map { _1.text.squish }.grep(/\AOnly|Only (the )?staff/).join(" ")
  end
end
