require "test_helper"

# A WhatsApp number on more than one account (question P45, waits for Joshua): only staff are told,
# so they can help the person back to their first account.
class Admin::SharedNumbersTest < ActiveSupport::TestCase
  test "no number means no other accounts" do
    user = users(:lisa)
    user.update!(whatsapp_number: nil)
    User.create!(name: "No Number", email: "none@example.sg")
    assert_empty Admin::SharedNumbers.others(user)
  end

  test "a number on one account alone has no others" do
    users(:lisa).update!(whatsapp_number: "+6591230000")
    assert_empty Admin::SharedNumbers.others(users(:lisa))
  end

  test "it names the other accounts with the same number, newest first, and not the login itself" do
    users(:lisa).update!(whatsapp_number: "+6591231234")
    older = User.create!(name: "Lisa Old", email: "lisa.old@example.sg", whatsapp_number: "+6591231234",
                         created_at: t("2026-01-01 09:00"))
    newer = User.create!(name: "Lisa New", email: "lisa.new@example.sg", whatsapp_number: "+6591231234",
                         created_at: t("2026-11-01 09:00"))

    others = Admin::SharedNumbers.others(users(:lisa))
    assert_equal [ newer, older ], others.to_a
    assert_not_includes others, users(:lisa)
  end

  test "a different number is not a match" do
    users(:lisa).update!(whatsapp_number: "+6591231234")
    User.create!(name: "Someone Else", email: "else@example.sg", whatsapp_number: "+6599990000")
    assert_empty Admin::SharedNumbers.others(users(:lisa))
  end
end
