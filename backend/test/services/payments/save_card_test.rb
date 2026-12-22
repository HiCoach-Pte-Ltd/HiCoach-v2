require "test_helper"

class PaymentsSaveCardTest < ActiveSupport::TestCase
  def now = t("2026-12-12 09:00")
  def lisa = users(:lisa)

  # Starts a card for the user and, as Airwallex's form would, finishes it.
  def start(fake, user, finish: true, **card)
    setup = Payments::StartCard.new(user).call
    fake.complete_setup(setup[:intent_id], **card) if finish
    setup[:intent_id]
  end

  def save(user, intent_id) = Payments::SaveCard.new(user, intent_id: intent_id, now: now).call

  test "starting a card gives the form what it needs and makes the customer once" do
    with_payments do
      first = Payments::StartCard.new(lisa).call
      assert_equal %i[client_secret currency env intent_id], first.keys.sort
      assert_equal [ "SGD", "sandbox" ], [ first[:currency], first[:env] ]
      customer = lisa.reload.airwallex_customer_id
      assert customer.present?

      second = Payments::StartCard.new(lisa).call
      assert_not_equal first[:intent_id], second[:intent_id]
      assert_equal customer, lisa.reload.airwallex_customer_id
    end
  end

  test "a card that passed its check is saved" do
    with_payments do |fake|
      card = save(lisa, start(fake, lisa))
      assert_equal "Visa ending 4242", card.label
      assert_equal [ "active", 12, 2030 ], [ card.status, card.expiry_month, card.expiry_year ]
      assert_equal card, lisa.usable_card(now.to_date)
    end
  end

  { "apple_pay" => "Apple Pay", "google_pay" => "Google Pay" }.each do |wallet, name|
    test "a card added with #{name} is saved the same way and says so; one from abroad is refused the same way" do
      with_payments do |fake|
        card = save(lisa, start(fake, lisa, wallet: wallet))
        assert_equal "#{name} (Visa ending 4242)", card.label
        assert_equal card, lisa.usable_card(now.to_date)

        abroad = start(fake, lisa, wallet: wallet, issuer_country: "MY")
        assert_equal "card_not_singapore", assert_raises(Requests::Refused) { save(lisa, abroad) }.code
        assert_equal [ card ], lisa.payment_cards.active.to_a
      end
    end
  end

  test "saving the same card twice keeps one" do
    with_payments do |fake|
      intent = start(fake, lisa)
      assert_equal save(lisa, intent), save(lisa, intent)
      assert_equal 1, lisa.payment_cards.count
      assert_empty fake.disabled
    end
  end

  test "a new card replaces the old one and ends its permission" do
    with_payments do |fake|
      old = save(lisa, start(fake, lisa))
      new = save(lisa, start(fake, lisa, brand: "mastercard", last4: "5454"))
      assert_equal [ "replaced", now ], [ old.reload.status, old.replaced_at ]
      assert_equal [ new ], lisa.payment_cards.active.to_a
      assert_equal [ old.consent_id ], fake.disabled
    end
  end

  test "the new card stands when the old permission can't be ended" do
    with_payments do |fake|
      save(lisa, start(fake, lisa))
      intent = start(fake, lisa, last4: "5454")
      fake.define_singleton_method(:disable_consent) { |_id| raise Payments::Unavailable, "down" }
      assert_equal "5454", save(lisa, intent).last4
    end
  end

  test "someone else's card set-up is refused" do
    with_payments do |fake|
      theirs = start(fake, users(:marcus))
      Payments::StartCard.new(lisa).call
      error = assert_raises(Requests::Refused) { save(lisa, theirs) }
      assert_equal "card_not_saved", error.code
      assert_equal 0, PaymentCard.count
    end
  end

  test "a card the form never finished, or that didn't pass, is refused" do
    with_payments do |fake|
      assert_raises(Requests::Refused) { save(lisa, start(fake, lisa, finish: false)) }
      assert_raises(Requests::Refused) { save(lisa, start(fake, lisa, status: "REQUIRES_CUSTOMER_ACTION")) }
      assert_raises(Requests::Refused) { save(lisa, start(fake, lisa, next_triggered_by: "customer")) }
      assert_raises(Requests::Refused) { save(lisa, start(fake, lisa, last4: "")) }
      assert_raises(Requests::Refused) { save(lisa, "") }
      assert_equal 0, PaymentCard.count
    end
  end

  # Only cards issued in Singapore are taken (decided 9 Dec 2026).
  test "a card issued outside Singapore is refused, given up at Airwallex, and the old card stays" do
    with_payments do |fake|
      old = save(lisa, start(fake, lisa))
      assert_equal "SG", old.issuer_country

      foreign = start(fake, lisa, last4: "0008", issuer_country: "US")
      error = assert_raises(Requests::Refused) { save(lisa, foreign) }
      assert_equal [ "card_not_singapore", "HiCoach only takes cards issued in Singapore. Use a card from a Singapore bank." ],
                   [ error.code, error.message ]
      assert_equal [ old ], lisa.payment_cards.to_a
      assert_equal "active", old.reload.status
      assert_equal [ fake.intent(foreign).consent_id ], fake.disabled
    end
  end

  test "a card whose country Airwallex doesn't give is refused too" do
    with_payments do |fake|
      error = assert_raises(Requests::Refused) { save(lisa, start(fake, lisa, issuer_country: nil)) }
      assert_equal "card_not_singapore", error.code
      assert_equal 0, PaymentCard.count
    end
  end

  test "the test site's own test-card countries are added, and never with the live keys" do
    assert_equal %w[SG], Payments.countries_from(nil, nil)
    assert_equal %w[SG US TH], Payments.countries_from(nil, "us, TH,,usa,1")
    assert_equal %w[SG], Payments.countries_from("1", "US")
    assert_equal %w[SG], Payments.card_countries
    assert Payments.card_allowed?("sg")
    assert_not Payments.card_allowed?("US")
    assert_not Payments.card_allowed?(nil)
  end

  test "nobody saves a card before starting one" do
    with_payments do |fake|
      theirs = start(fake, users(:marcus))
      assert_raises(Requests::Refused) { save(lisa, theirs) }
    end
  end

  test "Airwallex being down is said, and nothing is saved" do
    with_payments do |fake|
      intent = start(fake, lisa)
      fake.down = true
      assert_raises(Payments::Unavailable) { save(lisa, intent) }
      assert_raises(Payments::Unavailable) { Payments::StartCard.new(users(:marcus)).call }
      assert_equal 0, PaymentCard.count
      assert_nil users(:marcus).reload.airwallex_customer_id
    end
  end
end
