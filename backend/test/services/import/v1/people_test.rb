require "test_helper"
require "support/v1_database"

# Given the made-up v1 people (test/support/v1/people.rb), what v2 holds after the import.
class Import::V1::PeopleTest < ActiveSupport::TestCase
  include V1Database::Connected

  # Piece 1 alone: later pieces add roles and rows of their own (coaches_test.rb).
  def import(test_accounts: Import::V1::People::TEST_ACCOUNTS, **options)
    Import::V1::Run.call(write: true, steps: [ Import::V1::People.new(test_accounts:) ], **options)
  end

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

  test "a name is tidied, and a login with no name gets the start of its email and is asked for one" do
    import

    assert_equal "Daniel Reyes", moved(:daniel).name
    assert_not moved(:daniel).name_needed
    assert_equal "tom", moved(:tom).name
    assert moved(:tom).name_needed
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

    reasons = { closed: "closed_in_v1", unconfirmed: "never_confirmed", staff: "staff_account", seeded: "test_account",
                james: "email_shared_in_v1", james_capitals: "email_shared_in_v1", no_email: "no_valid_email" }
    reasons.each do |name, reason|
      assert_equal reason, left_out(name), name
      assert_nil moved(name), name
    end
    gone = %w[sarah@oldapp.example ops@oldapp.example seed.coach@hicoach.com james.wong@oldapp.example]
    assert_empty User.where("lower(email) IN (?)", gone)
    assert_empty User.where("email LIKE '%_deleted@%'")
  end

  test "an account v1 had switched off is written switched off, and cannot sign in" do
    freeze_time
    import

    alex = moved(:switched_off)
    assert_equal Time.utc(2026, 2, 1), alex.switched_off_at
    assert_equal Time.current, moved(:inactive).switched_off_at, "v1 kept no day, so it is the time of the run"
    assert_equal "Alex Tan", alex.name
    assert_nil left_out(:switched_off)
    assert_raises(Identity::Access::Refused) { Identity::PasswordLogin.call(email: alex.email, password: V1Database::PASSWORD) }
    assert_nil Identity::PasswordLogin.call(email: alex.email, password: "not-his-password")
    assert_nil moved(:lisa).switched_off_at
  end

  test "an account that is switched off and also in a left-out group is left out for that reason" do
    import

    assert_equal "never_confirmed", left_out(:off_unconfirmed)
    assert_nil moved(:off_unconfirmed)
    assert_empty User.where(email: "wei@oldapp.example")
  end

  test "a switched-off account with an open account's email in other capitals is left out, and the open one is written" do
    import

    assert_equal "email_shared_in_v1", left_out(:off_twin)
    assert_nil moved(:lisa).switched_off_at
    assert_equal 1, User.where("lower(email) = 'lisa.moh@oldapp.example'").count
  end

  test "a switched-off v1 account whose email v2 already has is left out, and v2's login is left as it is" do
    marcus = users(:marcus).attributes

    import

    assert_equal "switched_off_in_v1_login_in_v2", left_out(:off_in_v2)
    assert_nil moved(:off_in_v2)
    assert_equal marcus, users(:marcus).reload.attributes
  end

  test "the same when v2's login with that email is itself switched off: it is left out and v2's login stays as it is" do
    users(:marcus).update_columns(switched_off_at: Time.utc(2026, 12, 1))
    marcus = users(:marcus).reload.attributes

    import

    assert_equal "switched_off_in_v1_login_in_v2", left_out(:off_in_v2)
    assert_nil moved(:off_in_v2)
    assert_equal marcus, users(:marcus).reload.attributes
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

    assert_equal 20, users.in_v1
    assert_equal 9, users.written
    assert_equal({ "joined_existing_login" => 1 }, users.joined)
    assert_equal({ "closed_in_v1" => 1, "email_shared_in_v1" => 3, "never_confirmed" => 2, "no_valid_email" => 1,
                   "staff_account" => 1, "switched_off_in_v1_login_in_v2" => 1, "test_account" => 1 }, users.skipped)
    assert_equal({ "apple_id_kept_aside" => 1, "google_id_kept_aside" => 2, "name_from_email" => 1, "password_not_carried" => 1,
                   "written_switched_off" => 2 }, users.notes)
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
