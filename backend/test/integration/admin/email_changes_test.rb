require "test_helper"
require_relative "admin_test_helper"

# Staff change a sign-in email from the person's page (Admin::EmailChanges; question P54, waits for
# Joshua): only an approver, with a note, and the old address is told.
class AdminEmailChangesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)

  test "an approver sees the form, changes the email, and the old address is told" do
    old = lisa.email
    sign_in_approver
    get admin_student_path(lisa)
    assert_select "#email form input[name=email]"

    assert_enqueued_email_with AccountMailer, :email_changed, args: [ old, lisa.name ] do
      post admin_account_email_path(lisa), params: { email: "moved@example.sg", reason: "Checked the WhatsApp number on file." }
    end
    assert_redirected_to admin_student_path(lisa, anchor: "email")
    assert_equal "moved@example.sg", lisa.reload.email
    assert_equal "moved@example.sg", lisa.email_changes.sole.to_email

    get admin_student_path(lisa)
    assert_select "#email ul.admin-list li", /Changed from #{Regexp.escape(old)} to moved@example\.sg/
  end

  test "a staff member who doesn't approve payouts sees no form and can't change it" do
    sign_in_staff
    get admin_student_path(lisa)
    assert_select "#email form", false
    assert_select "#email", /approve payouts/

    assert_no_enqueued_emails do
      post admin_account_email_path(lisa), params: { email: "moved@example.sg", reason: "x" }
    end
    assert_redirected_to admin_student_path(lisa, anchor: "email")
    assert_not_equal "moved@example.sg", lisa.reload.email
  end

  test "a shut account's page doesn't say that it signs in with its email" do
    sign_in_approver
    { closed_at: "closed", switched_off_at: "switched off" }.each do |by, how|
      lisa.update_columns(closed_at: nil, switched_off_at: nil, by => Time.current)
      get admin_student_path(lisa)
      assert_select "#email", { text: /The account signs in with/, count: 0 }
      assert_select "#email", /This account is #{how}, so nobody can sign in to it/
      assert_select "#email form", false
    end
  end

  test "signed out, the change is refused" do
    post admin_account_email_path(lisa), params: { email: "moved@example.sg", reason: "x" }
    assert_redirected_to admin_sign_in_path
    assert_not_equal "moved@example.sg", lisa.reload.email
  end
end
