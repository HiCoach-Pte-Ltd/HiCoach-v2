require "test_helper"
require "support/v1_database"

# Given the made-up v1 people (test/support/v1/people.rb), what v2 holds after the import.
class Import::V1::PeopleTest < ActiveSupport::TestCase
  include V1Database::Connected

  def import(**options) = Import::V1::Run.call(write: true, **options)

  test "an email-and-password login still works, whatever capitals v1 kept the email in" do
    import

    lisa = moved(:lisa)
    assert_equal "lisa.moh@oldapp.example", lisa.email
    assert_equal "Lisa Moh", lisa.name
    assert_equal lisa, Identity::PasswordLogin.call(email: "Lisa.Moh@OldApp.example", password: V1Database::PASSWORD)
    assert_nil Identity::PasswordLogin.call(email: "lisa.moh@oldapp.example", password: "not-her-password")
  end

  test "a login keeps the day it was made, and starts with no role, WhatsApp number or Airwallex customer" do
    import

    lisa = moved(:lisa)
    assert_equal Time.utc(2024, 3, 5, 1, 30), lisa.created_at
    assert_equal Time.utc(2026, 11, 20, 9, 0), lisa.updated_at
    assert_equal [], lisa.roles
    assert_nil lisa.whatsapp_number
    assert_nil lisa.airwallex_customer_id
  end

  test "a name is tidied, and a login with no name gets the start of its email" do
    import

    assert_equal "Daniel Reyes", moved(:daniel).name
    assert_equal "tom", moved(:tom).name
  end

  test "v1's Google and Apple ids are kept aside, not trusted" do
    import

    daniel = moved(:daniel)
    assert_nil daniel.google_uid
    assert_equal "google-daniel", daniel.v1_google_uid
    assert_nil moved(:tom).apple_uid
    assert_equal "apple-tom", moved(:tom).v1_apple_uid
  end

  test "a Google or Apple sign-in that v2 has checked finds the moved login by its email" do
    import

    google = { uid: "google-daniel", email: "daniel@oldapp.example", name: "Daniel Reyes", hd: "oldapp.example" }
    assert_equal moved(:daniel), Identity::SocialLogin.google(google)
    assert_equal "google-daniel", moved(:daniel).google_uid

    assert_equal moved(:tom), Identity::SocialLogin.apple({ uid: "apple-tom", email: "tom@oldapp.example" }, name: nil)
  end

  test "the Google or Apple id v1 held opens nobody's login on its own, and makes no new one" do
    import

    # Daniel and Chloe share the Google id in v1: under another email nobody can tell whose the sign-in is.
    google = { uid: "google-daniel", email: "someone.else@oldapp.example", name: "Someone", hd: "oldapp.example" }
    assert_no_difference("User.count") do
      assert_raises(Identity::SocialLogin::SignInAnotherWay) { Identity::SocialLogin.google(google) }
      # Tom alone has the Apple id: a code to his own email comes first.
      assert_raises(Identity::SignInCode::Needed) { Identity::SocialLogin.apple({ uid: "apple-tom", email: nil }, name: nil) }
    end
    assert_equal [ nil, nil, nil ], [ moved(:daniel).google_uid, moved(:chloe).google_uid, moved(:tom).apple_uid ]
  end

  test "two v1 logins with the same Google id are both moved" do
    import

    assert_equal "google-daniel", moved(:chloe).v1_google_uid
    assert_equal "chloe@oldapp.example", moved(:chloe).email
  end

  test "a password that isn't a bcrypt hash is not carried, and the login has none" do
    import

    ben = moved(:ben)
    assert_nil ben.encrypted_password
    assert_nil Identity::PasswordLogin.call(email: ben.email, password: "")
  end

  test "who is left out, and why" do
    import

    reasons = { closed: "closed_in_v1", switched_off: "switched_off_in_v1", inactive: "switched_off_in_v1",
                unconfirmed: "never_confirmed", staff: "staff_account", seeded: "test_account",
                james: "email_shared_in_v1", james_capitals: "email_shared_in_v1", no_email: "no_valid_email" }
    reasons.each do |name, reason|
      assert_equal reason, left_out(name), name
      assert_nil moved(name), name
    end
    gone = %w[alex@oldapp.example marcus@oldapp.example sarah@oldapp.example ops@oldapp.example seed.coach@hicoach.com
              james.wong@oldapp.example]
    assert_empty User.where("lower(email) IN (?)", gone)
    assert_empty User.where("email LIKE '%_deleted@%'")
  end

  test "a v1 person whose email v2 already has is joined to that login, which is left as it is" do
    priya = users(:priya).attributes
    logins = User.where("lower(email) = 'priya@example.sg'").count

    import

    assert_equal users(:priya), moved(:in_v2_already)
    assert_nil left_out(:in_v2_already)
    assert_equal priya, users(:priya).reload.attributes
    assert_equal logins, User.where("lower(email) = 'priya@example.sg'").count
  end

  test "a v1 admin who also coaches is moved, without the admin role; one who doesn't is left out" do
    import

    assert_equal "maya@oldapp.example", moved(:maya).email
    assert_equal [], moved(:maya).roles
    assert_equal "staff_account", left_out(:staff)
  end

  test "spaces around a v1 email are dropped" do
    import

    assert_equal "nora.tan@oldapp.example", moved(:nora).email
  end

  test "the run can be told of more made-up accounts to leave out" do
    import(test_accounts: [ "@hicoach.com", "tom@oldapp.example" ])

    assert_equal "test_account", left_out(:tom)
    assert_equal "test_account", left_out(:seeded)
    assert moved(:lisa)
  end

  test "the report counts each case" do
    users = import.tables["users"]

    assert_equal 17, users.in_v1
    assert_equal 7, users.written
    assert_equal({ "joined_existing_login" => 1 }, users.joined)
    assert_equal({ "closed_in_v1" => 1, "email_shared_in_v1" => 2, "never_confirmed" => 1,
                   "no_valid_email" => 1, "staff_account" => 1, "switched_off_in_v1" => 2, "test_account" => 1 }, users.skipped)
    assert_equal({ "apple_id_kept_aside" => 1, "google_id_kept_aside" => 2, "name_from_email" => 1, "password_not_carried" => 1 },
                 users.notes)
  end
end

class Import::V1::PeopleSignInTest < ActionDispatch::IntegrationTest
  include V1Database::Connected

  test "after the move, the app signs a v1 person in with their old email and password" do
    Import::V1::Run.call(write: true)

    post "/api/v1/sessions", params: { email: "Lisa.Moh@OldApp.example", password: V1Database::PASSWORD }, as: :json

    assert_response :success
    assert response.parsed_body["token"].present?
  end
end
