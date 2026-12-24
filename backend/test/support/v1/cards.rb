# The made-up saved cards of the made-up v1, and each person's customer at Stripe. Nobody here is real, and no
# card number is here or in v1.
module V1Database
  stamps = { created_at: Time.utc(2025, 6, 1), updated_at: Time.utc(2025, 6, 1) }
  card = lambda do |name, person, last_4, **more|
    { id: id("card-#{name}"), user_id: id(person), provider: "stripe", payment_method_id: "pm_#{name}", brand: "visa", last_4:,
      expiry_month: 12, expiry_year: 2030, is_default: true, active: true }.merge(stamps).merge(more)
  end
  add "payment_methods", [
    # Lisa's default card moves; her other one doesn't.
    card.call(:lisa, :lisa, "4242"),
    card.call(:lisa_other, :lisa, "1111", is_default: false, updated_at: Time.utc(2026, 5, 1)),
    # Two default cards: the one changed last is hers.
    card.call(:chloe_old, :chloe, "2222"),
    card.call(:chloe, :chloe, "5454", brand: "mastercard", updated_at: Time.utc(2026, 5, 1)),
    # Past its date in v1.
    card.call(:tom, :tom, "3333", expiry_month: 1, expiry_year: 2026),
    # Switched off after a failed charge, so none moves.
    card.call(:nora, :nora, "4444", active: false),
    # Switched on, but not the default.
    card.call(:maya, :maya, "5555", is_default: false),
    # No customer at Stripe on record.
    card.call(:ben, :ben, "6666"),
    # A login that doesn't move.
    card.call(:closed, :closed, "7777")
  ]

  customer = ->(person) { { id: id("stripe-#{person}"), user_id: id(person), customer_id: "cus_#{person}" }.merge(stamps) }
  add "stripe_credentials", [
    customer.call(:lisa), customer.call(:chloe), customer.call(:tom), customer.call(:nora), customer.call(:maya), customer.call(:closed),
    { id: id("stripe-ben"), user_id: id(:ben), customer_id: nil, account_id: "acct_ben" }.merge(stamps)
  ]
end
