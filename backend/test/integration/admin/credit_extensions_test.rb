require "test_helper"
require_relative "admin_test_helper"

# Extending a student's credit from their page in the admin panel (spec, "Charging and credits",
# decided by Joshua on 9 Dec 2026).
class AdminCreditExtensionsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  NOW = "2026-12-12 12:00"

  def lisa = users(:lisa)

  # Lisa's 3 h tennis package with Daniel, last day Sun 31 Jan 2027.
  def package
    @package ||= CreditBatch.create!(payer: lisa, coach_profile: coach_profiles(:daniel), sport: sports(:tennis), source: "package",
                                     minutes: 180, added_at: t("2026-11-01 10:00"), expires_on: Date.new(2027, 1, 31))
  end

  def extend_it(expires_on, reason = "Away for surgery in January")
    travel_to(t(NOW)) { post admin_credit_batch_extension_path(package), params: { expires_on: expires_on, reason: reason } }
  end

  test "signed out, extending asks to sign in and changes nothing" do
    extend_it("2027-02-28")
    assert_redirected_to admin_sign_in_path
    assert_equal Date.new(2027, 1, 31), package.reload.expires_on
  end

  test "the student's page has a form for each batch, and extending shows on the page" do
    package
    sam = sign_in_staff
    travel_to(t(NOW)) { get admin_student_path(lisa) }
    page = CGI.unescapeHTML(response.body)
    assert_includes page, admin_credit_batch_extension_path(package)
    assert_includes page, "3 h package"
    assert_includes page, %(min="2027-02-01" max="2027-12-12")

    extend_it("2027-02-28")
    assert_redirected_to admin_student_path(lisa, anchor: "money")
    assert_equal "Lisa Moh's tennis credit with Daniel Reyes now lasts until Sun 28 Feb 2027.", flash[:notice]
    assert_equal Date.new(2027, 2, 28), package.reload.expires_on
    assert_equal sam, CreditExtension.sole.staff
    assert Notification.exists?(user: lisa, kind: "credit_extended")

    travel_to(t(NOW)) { get admin_student_path(lisa) }
    page = CGI.unescapeHTML(response.body)
    assert_includes page, "Extended by Sam Staff"
    assert_includes page, "31 Jan 2027 to 28 Feb 2027. "
    assert_includes page, "Away for surgery in January"
  end

  test "a refusal comes back as a message and changes nothing" do
    sign_in_staff
    extend_it("2027-02-28", " ")
    assert_redirected_to admin_student_path(lisa, anchor: "money")
    assert_equal "Write why the credit is extended.", flash[:alert]

    [ "not a date", "9" * 200 ].each do |typed|
      extend_it(typed)
      assert_equal "Pick the new last day.", flash[:alert]
    end

    extend_it("2028-01-01")
    assert_equal "Pick a day no later than Sun 12 Dec 2027.", flash[:alert]
    assert_equal Date.new(2027, 1, 31), package.reload.expires_on
    assert_not CreditExtension.exists?
  end
end
