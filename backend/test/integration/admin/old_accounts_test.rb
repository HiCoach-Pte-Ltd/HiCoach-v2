require "test_helper"
require_relative "admin_test_helper"

# Joining a student's two accounts, from the first press to the last: staff's page, the student's page, staff's page (P49).
class AdminOldAccountsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include ActionMailer::TestHelper

  setup do
    @lisa = users(:lisa)
    @new = User.create!(email: "lisa.new@example.sg", name: "Lisa", password: "correct-horse", roles: %w[student], whatsapp_number: "+6591234567")
  end

  def page = CGI.unescapeHTML(response.body).squish
  def path = admin_student_old_account_path(@lisa)

  test "a new account without a name or a number is asked for both after the code, and then reads that the code was right" do
    @new.update!(whatsapp_number: nil, name_needed: true)
    sign_in_approver
    perform_enqueued_jobs { post path, params: { email: @new.email } }
    code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]
    student = open_session
    student.post "/auth/password", params: { email: @new.email, password: "correct-horse", return_to: "/account/earlier" }
    student.post "/account/earlier", params: { code: code }
    student.follow_redirect!
    student.assert_select "h1", "Your name"
    student.post "/account/name", params: { name: "Lisa Moh", return_to: "/account" }
    student.follow_redirect!
    student.assert_select "h1", "Your WhatsApp number"
    student.post "/account/whatsapp_number", params: { whatsapp_number: "1", return_to: "/account" }
    student.follow_redirect!
    student.assert_select "#whatsapp-number-error"
    student.post "/account/whatsapp_number", params: { whatsapp_number: "91234567", return_to: "/account" }
    student.follow_redirect!
    student.assert_select ".web-notice", /That's the right code/
    student.get "/account"
    student.assert_select ".web-notice", 0
  end

  test "an approver starts it, the student types the code on the new account, and the approver moves it" do
    old_email = @lisa.email
    student = open_session
    student.post "/auth/password", params: { email: @new.email, password: "correct-horse", return_to: "/account" }
    student.get "/account/earlier"
    student.assert_redirected_to "/account"

    sign_in_approver
    perform_enqueued_jobs { post path, params: { email: " Lisa.New@example.sg " } }
    assert_redirected_to admin_student_path(@lisa, anchor: "old-account")
    get admin_student_path(@lisa)
    assert_includes page, "Waiting for the code sent to #{old_email}."
    assert_select "#old-account button", text: "Move", count: 0

    student.get "/account"
    student.assert_select "a[href='/account/earlier']"
    student.get "/account/earlier"
    assert_not_includes student.response.body, old_email
    student.post "/account/earlier", params: { code: "1" }
    student.follow_redirect!
    student.assert_select "#code-error", /not right/
    assert_emails(1) { perform_enqueued_jobs { student.post "/account/earlier/code" } }
    student.follow_redirect!
    student.assert_select ".web-notice", "A new code is on its way. Only the newest code works."
    student.post "/account/earlier", params: { code: ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/] }
    student.follow_redirect!
    student.assert_select ".web-notice", /That's the right code.*emails you at lisa.new@example.sg/

    join = AccountJoin.sole
    get admin_student_path(@lisa)
    assert_select "#old-account form[data-ask] button", "Move"
    # One name on both: the email, the day and the sign-in still tell staff which is which.
    @new.update!(name: @lisa.name, created_at: Time.zone.parse("2026-12-20 09:00"))
    get admin_student_path(@lisa)
    lines = css_select("#both-accounts li").map { _1.text.squish }
    assert_match(/\AThis account: #{@lisa.name}, #{old_email}\. Joined .+\. Signs in with /, lines.first)
    assert_equal "The empty one: #{@lisa.name}, lisa.new@example.sg. Joined Sun 20 Dec 2026, 9:00 am. Signs in with password.", lines.last
    assert_select "#old-account a[href='#{admin_student_path(@new)}']", @new.name
    patch path, params: { join_id: join.id }
    assert_match "signs in with lisa.new@example.sg now", flash[:notice]
    get admin_student_path(@lisa)
    assert_includes page, "Moved by Sam Staff"
    assert_includes page, "The earlier email was #{old_email}."
    get admin_student_path(@new)
    assert_select "#account-joined a[href='#{admin_student_path(@lisa)}']"
    assert_select "#account-closed", /\AClosed by HiCoach on /
    assert_includes page, "Nobody can start again with its email."

    # Signed out of the empty account; the new email's password opens the first one.
    student.get "/account"
    student.assert_select "form[action='/auth/password']"
    student.post "/auth/password", params: { email: "lisa.new@example.sg", password: "correct-horse", return_to: "/account" }
    student.get "/account"
    student.assert_select ".web-page-sub", @lisa.name
  end

  test "staff who don't approve payouts don't see it and can't do it, and signed out it asks to sign in" do
    post path, params: { email: @new.email }
    assert_redirected_to admin_sign_in_path
    get "/account/earlier"
    assert_redirected_to "/home?return_to=%2Faccount%2Fearlier"

    sign_in_staff
    get admin_student_path(@lisa)
    assert_select "#old-account", count: 0
    post path, params: { email: @new.email }
    assert_match "approves payouts", flash[:alert]
    assert_not AccountJoin.exists?
  end

  test "Stop ends it, and the student's page is gone" do
    sign_in_approver
    post path, params: { email: @new.email }
    delete path, params: { join_id: AccountJoin.sole.id }
    assert_equal "Stopped. Nothing was moved.", flash[:notice]
    get admin_student_path(@lisa)
    assert_includes page, "Stopped by Sam Staff"
    assert_nil AccountJoin.waiting_for(@new)
  end
end
