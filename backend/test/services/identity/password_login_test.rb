require "test_helper"
require "minitest/mock"

class Identity::PasswordLoginTest < ActiveSupport::TestCase
  # Every attempt must do exactly one bcrypt compare, or response time reveals which emails exist.
  def compares_for(email, password)
    count = 0
    counter = ->(*) { count += 1; false }
    Devise::Encryptor.stub(:compare, counter) { Identity::PasswordLogin.call(email: email, password: password) }
    count
  end

  test "one bcrypt compare per attempt in every case" do
    User.create!(email: "social@example.sg", name: "Social", google_uid: "g-1")
    {
      "unknown email" => [ "nobody@example.sg", "nope" ],
      "unknown email, empty password" => [ "nobody@example.sg", "" ],
      "unknown email, nil password" => [ "nobody@example.sg", nil ],
      "no-password user" => [ "social@example.sg", "nope" ],
      "no-password user, empty password" => [ "social@example.sg", "" ],
      "wrong password" => [ "daniel@example.sg", "nope" ],
      "empty password" => [ "daniel@example.sg", "" ],
      "nil password" => [ "daniel@example.sg", nil ],
      "right password" => [ "daniel@example.sg", "correct-horse" ]
    }.each do |label, (email, password)|
      assert_equal 1, compares_for(email, password), label
    end
  end

  test "only the right password for a user with a password returns the user" do
    assert_equal users(:daniel), Identity::PasswordLogin.call(email: "daniel@example.sg", password: "correct-horse")
    assert_nil Identity::PasswordLogin.call(email: "daniel@example.sg", password: "")
    assert_nil Identity::PasswordLogin.call(email: "nobody@example.sg", password: "")
  end
end
