require "test_helper"

class PaymentCardTest < ActiveSupport::TestCase
  test "a card reads as its brand and last 4 digits" do
    assert_equal "Visa ending 4242", give_card(users(:lisa)).label
    assert_equal "Mastercard ending 5454", give_card(users(:marcus), brand: "MasterCard", last4: "5454").label
    assert_equal "Card ending 0005", PaymentCard.new(brand: "something new", last4: "0005").label
    assert_equal "Card ending 0005", PaymentCard.new(brand: nil, last4: "0005").label
    assert_equal "Apple Pay (Visa ending 4242)", PaymentCard.new(brand: "visa", last4: "4242", wallet: "apple_pay").label
    assert_equal "Google Pay (Visa ending 4242)", PaymentCard.new(brand: "visa", last4: "4242", wallet: "google_pay").label
  end

  test "a card works until the end of its expiry month" do
    card = give_card(users(:lisa), expiry_month: 12, expiry_year: 2026)
    assert_equal "12/26", card.expiry_label
    assert_not card.expired?(Date.new(2026, 12, 31))
    assert card.expired?(Date.new(2027, 1, 1))
  end

  test "a login has one active card at a time" do
    give_card(users(:lisa))
    assert_raises(ActiveRecord::RecordNotUnique) { give_card(users(:lisa)) }
    assert give_card(users(:lisa), status: "replaced").persisted?
  end

  test "only whole card details are kept" do
    assert_not PaymentCard.new(user: users(:lisa), consent_id: "cst_1", last4: "42424242", expiry_month: 12, expiry_year: 2030).valid?
    assert_not PaymentCard.new(user: users(:lisa), consent_id: "cst_1", last4: "4242", expiry_month: 13, expiry_year: 2030).valid?
  end

  test "the usable card is the active one that hasn't expired" do
    lisa = users(:lisa)
    assert_nil lisa.usable_card(Date.new(2026, 12, 12))
    card = give_card(lisa, expiry_month: 12, expiry_year: 2026)
    assert_equal card, lisa.usable_card(Date.new(2026, 12, 12))
    assert_nil lisa.usable_card(Date.new(2027, 1, 1))
  end
end
