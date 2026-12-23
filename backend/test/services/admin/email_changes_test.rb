require "test_helper"

# Staff change the sign-in email of an account (question P54, waits for Joshua): only an approver, a
# typed note, a record, and an email to the old address. Nothing else is touched.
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

  test "an email another account already uses is refused" do
    users(:marcus).update!(email: "taken@example.sg")
    assert_raises(Admin::Refused) { change(to: "taken@example.sg") }
    assert_no_enqueued_emails { assert_raises(Admin::Refused) { change(to: "TAKEN@example.sg") } }
  end

  test "a closed account is refused" do
    student.update!(closed_at: Time.current)
    assert_raises(Admin::Refused) { change }
  end
end
