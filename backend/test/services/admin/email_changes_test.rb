require "test_helper"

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
    # Signing in with the lost Google account no longer reaches this account.
    result = Identity::SocialLogin.google({ uid: "lost-google-uid", email: "lisa.moh@example.sg", name: "Lisa Moh", hd: nil })
    assert_not_equal student, result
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

  # The staff check leaves closed accounts out, ready for Q54 (#1554), which lets a closed account's
  # email be used again. Until #1554 is in, the model's own uniqueness still refuses it, and that is
  # caught so the words stay clean (not an error).
  test "an email only a closed account uses is refused cleanly, not with an error" do
    users(:marcus).update!(email: "taken@example.sg", closed_at: Time.current)
    e = assert_raises(Admin::Refused) { change(to: "taken@example.sg") }
    assert_equal :email, e.field
  end

  test "an email a sign-in still finds a closed account by is refused: staff had switched it off, or joined it to another" do
    users(:marcus).update_columns(email: "off@example.sg", switched_off_at: 4.years.ago, closed_at: 1.year.ago)
    users(:sarah_koh).update_columns(email: "joined@example.sg", closed_at: 1.year.ago)
    AccountJoin.create!(first: users(:daniel), second: users(:sarah_koh), started_by: approver, moved_at: 1.year.ago)
    [ "off@example.sg", "joined@example.sg" ].each do |to|
      assert_match "Another account already uses that email.", assert_raises(Admin::Refused) { change(to: to) }.message
    end
  end

  test "the old address is told, also when an account the person closed before still has it" do
    old = student.email
    users(:marcus).update_columns(email: "lisa.before@example.sg", closed_at: 1.year.ago)
    change
    users(:marcus).update_columns(email: old)
    assert_emails(1) { AccountMailer.email_changed(old, student.name).deliver_now }
  end

  test "a closed account is refused" do
    student.update!(closed_at: Time.current)
    assert_raises(Admin::Refused) { change }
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
