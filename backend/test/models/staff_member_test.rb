require "test_helper"

class StaffMemberTest < ActiveSupport::TestCase
  test "only a @hicoach.app email, kept in lower case" do
    assert_equal "sam@hicoach.app", StaffMember.create!(email: " Sam@HiCoach.app ").email
    assert_not StaffMember.new(email: "sam@gmail.com").valid?
    assert_not StaffMember.new(email: "sam@hicoach.app.evil.com").valid?
    assert_not StaffMember.new(email: "").valid?
  end

  test "an email is on the list once; after removal it can be added again" do
    first = StaffMember.create!(email: "sam@hicoach.app")
    assert_not StaffMember.new(email: "sam@hicoach.app").valid?
    first.update!(removed_at: Time.current)
    assert StaffMember.create!(email: "sam@hicoach.app").persisted?
  end

  test "STAFF_GOOGLE_DOMAIN changes the domain" do
    ENV["STAFF_GOOGLE_DOMAIN"] = "test.hicoach.app"
    assert StaffMember.new(email: "sam@test.hicoach.app").valid?
    assert_not StaffMember.new(email: "sam@hicoach.app").valid?
  ensure
    ENV.delete("STAFF_GOOGLE_DOMAIN")
  end
end
