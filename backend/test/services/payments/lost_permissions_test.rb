require "test_helper"

# A card approved in Airwallex's form whose answer never reached HiCoach (Payments::LostPermissions).
class PaymentsLostPermissionsTest < ActiveSupport::TestCase
  setup { travel_to t("2026-12-12 09:00") }

  def lisa = users(:lisa)
  def find = Payments::LostPermissions.new(lisa.reload, now: Time.current).find_card
  # The form is finished and its answer is lost. Returns [the payment, the permission].
  def lose(fake, user: lisa, **card)
    intent = Payments::StartCard.new(user.reload).call[:intent_id]
    [ intent, fake.complete_setup(intent, **card) ]
  end
  def save(intent) = Payments::SaveCard.new(lisa.reload, intent_id: intent, now: Time.current).call

  test "the card is taken over once, and the answer that comes late changes nothing" do
    with_payments do |fake|
      intent, consent = lose(fake)
      card = find
      assert_equal [ consent, "active", "4242", "SG" ], [ card.consent_id, card.status, card.last4, card.issuer_country ]
      assert_nil find
      assert_equal card, save(intent)
      travel 1.day
      assert_nil find
      assert_equal [ card ], lisa.payment_cards.to_a
      assert_empty fake.disabled
      assert_empty fake.captured
    end
  end

  test "of two, the newest is the card; the older one is ended once it is a day old" do
    with_payments do |fake|
      _, old = lose(fake)
      travel 10.minutes
      _, new = lose(fake, last4: "5454")
      assert_equal new, find.consent_id
      assert_empty fake.disabled
      travel 1.day
      find
      assert_equal [ old ], fake.disabled
    end
  end

  test "with a card saved, a lost one doesn't take its place: it is ended after a day" do
    with_payments do |fake|
      card = save(lose(fake).first)
      _, lost = lose(fake, last4: "5454")
      assert_nil find
      assert_empty fake.disabled
      travel 23.hours
      assert_nil find
      assert_empty fake.disabled
      travel 61.minutes
      assert_nil find
      assert_equal [ lost ], fake.disabled
      assert_equal [ card ], lisa.payment_cards.active.to_a
    end
  end

  test "a card saved while Airwallex is asked about a lost one stays the card" do
    with_payments do |fake|
      _, lost = lose(fake)
      intent, = lose(fake, last4: "5454")
      waiting, saving = true, -> { save(intent) }
      ask = fake.method(:consent)
      fake.define_singleton_method(:consents) { |id| super(id).select { _1.id == lost } }
      fake.define_singleton_method(:consent) do |id|
        ask.call(id).tap do
          next unless waiting && id == lost

          waiting = false
          saving.call
        end
      end
      assert_nil find
      assert_equal [ "5454" ], lisa.payment_cards.active.map(&:last4)
      assert_empty fake.disabled
    end
  end

  # The bank's page stayed open for 70 minutes, and "Use a different card" was pressed in another tab before the
  # answer was saved.
  test "a new card approved late isn't ended just before it is saved" do
    with_payments do |fake|
      old = save(lose(fake).first)
      intent, new = lose(fake, last4: "5454")
      travel 70.minutes
      assert_nil find
      assert_empty fake.disabled
      card = save(intent)
      assert_equal [ [ card ], new ], [ lisa.payment_cards.active.to_a, card.consent_id ]
      assert_equal [ old.consent_id ], fake.disabled
    end
  end

  test "one that wasn't approved in the card step, or that can't be told, is ended and never kept" do
    with_payments do |fake|
      paid = fake.complete_setup(fake.start_payment(customer_id: customer(lisa), amount_cents: 8000, order_id: "x").intent_id)
      fake.consent_becomes("cst_unknown", "VERIFIED", customer_id: customer(lisa))
      gone = fake.complete_setup(Payments::StartCard.new(lisa).call[:intent_id])
      nameless = [ "cst_unknown", gone ].to_h { |id| [ id, fake.consent(id).with(first_intent_id: ("int_gone" if id == gone), created_at: Time.current) ] }
      list = fake.consents(customer(lisa)).map { nameless.fetch(_1.id, _1) }
      fake.define_singleton_method(:consents) { |_| list }

      travel 25.hours
      assert_nil find
      assert_equal [ paid, "cst_unknown", gone ].sort, fake.disabled.sort
      assert_equal 0, PaymentCard.count
    end
  end

  test "a card from abroad is ended, and one that never passed its check is left alone" do
    with_payments do |fake|
      _, abroad = lose(fake, issuer_country: "MY")
      lose(fake, status: "REQUIRES_CUSTOMER_ACTION")
      travel 25.hours
      assert_nil find
      assert_equal [ abroad ], fake.disabled.uniq
      assert_equal 0, PaymentCard.count
    end
  end

  test "somebody else's permission in Airwallex's answer is never touched" do
    with_payments do |fake|
      Payments::StartCard.new(lisa).call
      _, theirs = lose(fake, user: users(:marcus))
      everyone = [ fake.consent(theirs) ]
      fake.define_singleton_method(:consents) { |_| everyone }
      travel 25.hours
      assert_nil find
      Payments::LostPermissions.new(lisa, now: Time.current).end_all
      assert_empty fake.disabled
      assert_equal 0, PaymentCard.count
    end
  end

  test "Airwallex out of reach halfway: nothing is ended or kept" do
    with_payments do |fake|
      lose(fake)
      fake.define_singleton_method(:intent) { |_| raise Payments::Unavailable, "down" }
      travel 25.hours
      assert_raises(Payments::Unavailable) { find }
      assert_empty fake.disabled
      assert_equal 0, PaymentCard.count
    end
  end

  test "someone who never started a card isn't asked about" do
    with_payments do |fake|
      fake.down = true
      assert_nil find
    end
  end

  def customer(user)
    Payments::StartCard.new(user.reload).call if user.airwallex_customer_id.blank?
    user.reload.airwallex_customer_id
  end
end
