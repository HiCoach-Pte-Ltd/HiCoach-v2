require "test_helper"

class PasswordResetCodeTest < ActiveSupport::TestCase
  def make(user, expires_at:)
    PasswordResetCode.create!(user: user, code_digest: PasswordResetCode.digest(user.id, "123456"), expires_at: expires_at)
  end

  test "expired lists codes whose time has run out" do
    old = make(users(:daniel), expires_at: 1.minute.ago)
    live = make(users(:lisa), expires_at: 10.minutes.from_now)
    assert_includes PasswordResetCode.expired, old
    assert_not_includes PasswordResetCode.expired, live
  end

  test "one code per user" do
    make(users(:daniel), expires_at: 10.minutes.from_now)
    assert_raises(ActiveRecord::RecordNotUnique) { make(users(:daniel), expires_at: 10.minutes.from_now) }
  end

  test "the digest depends on the user and the code, and matches only the right code" do
    record = make(users(:daniel), expires_at: 10.minutes.from_now)
    assert record.matches?("123456")
    assert_not record.matches?("123457")
    assert_not record.matches?(nil)
    assert_not_equal PasswordResetCode.digest(users(:daniel).id, "123456"), PasswordResetCode.digest(users(:lisa).id, "123456")
  end

  test "a sealed code reads back for 15 minutes only" do
    sealed = PasswordResetCode.seal("123456")
    assert_not_includes sealed, "123456"
    assert_equal "123456", PasswordResetCode.unseal(sealed)
    travel(16.minutes) { assert_nil PasswordResetCode.unseal(sealed) }
    assert_nil PasswordResetCode.unseal("rubbish")
  end
end
