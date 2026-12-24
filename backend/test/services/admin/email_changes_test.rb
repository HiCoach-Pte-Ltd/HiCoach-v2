require "test_helper"
require "support/apple_stand_in"

# Staff change the sign-in email of an account (question P54, waits for Joshua): only an approver, a
# typed note, a record, and an email to the old address. The account is handed over in full, so the
# owner gets in at the new address and a lost or stolen sign-in opens nothing more.
class Admin::EmailChangesTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  def student = users(:lisa)

  def approver
    @approver ||= users(:daniel_two).tap do |staff|
      StaffMember.create!(email: "approver@hicoach.app", user: staff, approves_payouts: true)
    end
  end

  def plain_staff
    @plain_staff ||= users(:alex).tap do |staff|
      StaffMember.create!(email: "desk@hicoach.app", user: staff)
    end
  end

  def change(to: "new@example.sg", reason: "Called back on the WhatsApp number on file.", by: approver)
    Admin::EmailChanges.change(student, to: to, reason: reason, by: by, now: Time.current)
  end

  # Lisa signs in only with Google, has no password, and has an open app sign-in.
  def google_only
    student.update!(google_uid: "lost-google-uid", encrypted_password: nil)
    student.allowlisted_jwts.create!(jti: "open-app-session", exp: 30.days.from_now)
  end

  test "an approver moves the account to the new email, records it, and emails the old address" do
    old = student.email
    assert_enqueued_email_with AccountMailer, :email_changed, args: [ old, student.name ] do
      change
    end
    assert_equal "new@example.sg", student.reload.email
    record = student.email_changes.sole
    assert_equal old, record.from_email
    assert_equal "new@example.sg", record.to_email
    assert_equal "Called back on the WhatsApp number on file.", record.note
    assert_equal approver, record.staff
  end

  test "a Google-only owner is handed the account at the new address" do
    google_only
    change
    student.reload
    # The social links are gone, so the lost Google account no longer finds this account.
    assert_nil student.google_uid
    assert_nil student.apple_uid
    assert_nil student.v1_google_uid
    assert_nil student.v1_apple_uid
    # A password now exists, so "Forgot password?" at the new address lets the owner in.
    assert student.encrypted_password.present?
    # The owner resets it at the new address; the account can't be found by the old email.
    assert_nil User.find_by(email: "lisa.moh@example.sg")
    assert_equal student, User.find_by(email: "new@example.sg")
  end

  test "the lost sign-in opens nothing more" do
    google_only
    change
    student.reload
    # Every open app sign-in is gone, and a browser's sign-in is ended by the stamp.
    assert_empty student.allowlisted_jwts
    assert student.sign_ins_ended_at.present?
    # The lost Google account no longer reaches this account: it is asked what somebody new is asked.
    lost = { uid: "lost-google-uid", email: "lisa.moh@example.sg", name: "Lisa Moh", hd: nil }
    assert_raises(Identity::SocialLogin::AdultNeeded) { Identity::SocialLogin.google(lost) }
    assert_not_equal student, Identity::SocialLogin.google(lost, adult: true)
  end

  test "an old password no longer opens the account" do
    change
    assert_not student.reload.valid_password?("correct-horse")
  end

  test "an approver can't change their own sign-in email here" do
    e = assert_raises(Admin::Refused) do
      Admin::EmailChanges.change(approver, to: "new@example.sg", reason: "x", by: approver, now: Time.current)
    end
    assert_match "your own", e.message
  end

  test "a member who is on the staff list isn't changed here" do
    StaffMember.create!(email: "colleague@hicoach.app", user: student)
    e = assert_raises(Admin::Refused) { change }
    assert_match "Staff page", e.message
    assert_not_equal "new@example.sg", student.reload.email
  end

  test "the new email can't be a staff-domain address" do
    e = assert_raises(Admin::Refused) { change(to: "someone@hicoach.app") }
    assert_equal :email, e.field
    assert_not_equal "someone@hicoach.app", student.reload.email
  end

  test "only an approver may do it" do
    e = assert_raises(Admin::Refused) { change(by: plain_staff) }
    assert_match "approve payouts", e.message
    assert_not_equal "new@example.sg", student.reload.email
  end

  test "a note is required" do
    assert_raises(Admin::Refused) { change(reason: "  ") }
  end

  test "the email must be given and look like one" do
    assert_raises(Admin::Refused) { change(to: "") }
    assert_raises(Admin::Refused) { change(to: "not-an-email") }
  end

  test "the same email, in any case, is refused" do
    e = assert_raises(Admin::Refused) { change(to: student.email.upcase) }
    assert_equal :email, e.field
  end

  test "an email another open account already uses is refused" do
    users(:marcus).update!(email: "taken@example.sg")
    assert_raises(Admin::Refused) { change(to: "taken@example.sg") }
    assert_no_enqueued_emails { assert_raises(Admin::Refused) { change(to: "TAKEN@example.sg") } }
  end

  # As when somebody signs up again with it (Q54): marcus closed, and nobody signs in with that email.
  test "the email of an account its own person closed can be used" do
    users(:marcus).update!(email: "taken@example.sg", closed_at: Time.current)
    change(to: "Taken@example.sg")
    assert_equal student, Identity::Access.by_email("taken@example.sg")
  end

  test "the email of an account staff switched off stays refused after that account closes" do
    users(:marcus).update!(email: "taken@example.sg", switched_off_at: 3.years.ago, closed_at: Time.current)
    e = assert_raises(Admin::Refused) { change(to: "taken@example.sg") }
    assert_equal "Another account already uses that email.", e.message
  end

  # Lisa closed an account once and started again with the same email: mail to a closed account's address is held back.
  test "the old address is told although an older, closed account has it too" do
    User.create!(email: "older@example.sg", name: "Lisa Moh", closed_at: 1.month.ago).update_columns(email: student.email)
    old = student.email
    perform_enqueued_jobs { change }
    assert_equal [ [ old ] ], ActionMailer::Base.deliveries.select { _1.subject == "Your HiCoach sign-in email was changed" }.map(&:to)
  end

  test "nothing is changed while HiCoach can't send email" do
    old = student.email
    Emails.stub(:on?, false) { assert_raises(Admin::Refused) { change } }
    assert_equal old, student.reload.email
  end

  # The warning went to the address she can't read any more. Without this the account closes and the new address never hears.
  test "a warning that the unused account closes, sent to the old address, no longer closes it" do
    student.update_columns(last_seen_at: 4.years.ago, inactive_told_at: 20.days.ago)
    change
    assert_not Identity::Inactive.told?(student.reload)
  end

  test "an account moved from the old app that breaks a newer rule can still be handed over" do
    student.update_columns(name: "")
    change
    assert_equal "new@example.sg", student.reload.email
  end

  test "the lost Apple account's sign-in is ended at Apple, and Apple being down stops nothing" do
    AppleStandIn.with do |apple|
      student.update!(apple_uid: "lost-apple-uid")
      AppleLink.create!(user: student, client_id: "com.app.hiCoach", refresh_token: "lost-token")
      apple.down = true
      change
      assert_equal "new@example.sg", student.reload.email
      assert_equal 1, student.apple_links.count

      apple.down = false
      change(to: "newer@example.sg")
      assert_equal [ [ "com.app.hiCoach", "lost-token" ] ], apple.ended
      assert_empty student.apple_links.reload
    end
  end

  test "a closed account is refused" do
    student.update!(closed_at: Time.current)
    assert_raises(Admin::Refused) { change }
  end

  # Its old email and Google account would be free again, and the person staff shut out would start a new account with them.
  test "an account staff switched off is refused" do
    student.update!(switched_off_at: Time.current)
    e = assert_raises(Admin::Refused) { change }
    assert_equal "Lisa Moh's account is switched off, so its email can't be changed.", e.message
    assert_not_equal "new@example.sg", student.reload.email
  end

  # What a sign-in or a reset found by the old email just before the change was saved.
  def found_just_before(&)
    before = User.find(student.id)
    change
    Identity::Access.stub(:by_email, before, &)
  end

  test "the lost Google account signing in at the same moment isn't linked again" do
    lost = { uid: "lost-google-uid", email: "lisa.moh@gmail.com", name: "Lisa Moh", hd: nil }
    student.update!(email: lost[:email])
    found_just_before { assert_raises(Identity::InvalidToken) { Identity::SocialLogin.google(lost) } }
    assert_nil student.reload.google_uid
  end

  test "a password reset at the old address in the same moment opens nothing" do
    old = student.email
    found_just_before do
      EmailCodes.stub(:redeem, true) do
        assert_raises(Identity::PasswordReset::Refused) { Identity::PasswordReset.finish(email: old, code: "12345678", password: "a-new-password", place: "app") }
      end
    end
    assert_not student.reload.valid_password?("a-new-password")
  end

  test "a live chat that can't be cut stops nothing" do
    Chat::Live.stub(:cut, ->(_) { raise "no connection" }) { change }
    assert_equal "new@example.sg", student.reload.email
  end

  # The lost account's Google Calendar would otherwise go on receiving this account's lessons, with
  # the day, time and place, in the wrong person's calendar.
  test "a Google Calendar on the old address is disconnected when the email changes" do
    google_only
    conn = CalendarConnection.create!(user: student, google_account: "lost.owner@gmail.example", access_token: "at", refresh_token: "rt")
    change(to: "new@example.sg")
    assert_not CalendarConnection.exists?(conn.id), "the lost account's calendar is disconnected"
  end

  test "a calendar connected under the new address is the owner's own and is kept" do
    conn = CalendarConnection.create!(user: student, google_account: "new@example.sg", access_token: "at", refresh_token: "rt")
    change(to: "new@example.sg")
    assert CalendarConnection.exists?(conn.id), "the new owner's own calendar stays"
  end
end
