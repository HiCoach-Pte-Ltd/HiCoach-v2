require "test_helper"

class WhatsappNumberTest < ActiveSupport::TestCase
  test "8 digits are a Singapore number; spaces, hyphens, brackets and dots go" do
    assert_equal "+6591234567", WhatsappNumber.normalize("9123 4567")
    assert_equal "+6591234567", WhatsappNumber.normalize("+65 9123-4567")
    assert_equal "+60123456789", WhatsappNumber.normalize("+60 (12) 345.6789")
  end

  test "anything that isn't 8 digits or a number with its country code is refused" do
    [ "", nil, "912", "6591234567", "call me", "+65 9123", "+1234567890123456" ].each do |text|
      assert_nil WhatsappNumber.normalize(text), text.inspect
    end
  end

  test "a Singapore number reads in two groups, and opens its WhatsApp chat" do
    assert_equal "+65 9123 4567", WhatsappNumber.display("+6591234567")
    assert_equal "+60123456789", WhatsappNumber.display("+60123456789")
    assert_nil WhatsappNumber.display(nil)
    assert_equal "https://wa.me/6591234567", WhatsappNumber.chat_url("+6591234567")
  end

  test "a user's number is kept only in that form" do
    user = users(:priya)
    user.whatsapp_number = "9123 4567"
    refute user.valid?
    user.whatsapp_number = "+6591234567"
    assert user.valid?
    user.whatsapp_number = nil
    assert user.valid?
  end
end
