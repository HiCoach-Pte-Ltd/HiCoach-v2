require "test_helper"
require "support/v1_database"

# Who should have a saved card once the cards have moved, on the made-up v1 (test/support/v1/cards.rb).
class Import::V1::SavedCardsTest < ActiveSupport::TestCase
  include V1Database::Connected

  def count = travel_to(Time.utc(2027, 3, 1, 4)) { Import::V1::SavedCards.call }

  test "before the import it counts whose default card is still switched on" do
    words = count
    assert_includes words, "saved cards in v1: 9, of them switched on: 8"
    assert_includes words, "people with a card that is switched on: 6"
    assert_includes words, "whose default card should move: 5"
    assert_includes words, "past its expiry date in v1: 1"
    assert_includes words, "with no Stripe customer in v1, so they can't be matched: 1"
    assert_includes words, "with no default card, so none moves: 1"
    assert_includes words, "v2 holds no import yet"
  end

  test "with two default cards the one changed last is the person's" do
    assert_equal "pm_chloe", Import::V1::SavedCards.to_move.fetch(V1Database.id(:chloe))["payment_method_id"]
  end

  test "after the import it says who still has no card in v2, by id, and names nobody" do
    travel_to(Time.utc(2027, 3, 1, 4)) { Import::V1::Run.call(write: true) }
    lisa = moved(:lisa)
    lisa.update!(airwallex_customer_id: "cus_v2_lisa")
    lisa.payment_cards.create!(consent_id: "cst_lisa", last4: "4242", expiry_month: 12, expiry_year: 2030)

    words = count
    assert_includes words, "of those 5, in v2: 4 logins moved, 1 with a card, 3 still without one"
    ids = %i[chloe tom ben].map { moved(_1).id }.sort
    assert_includes words, "v2 login ids without one: #{ids.join(', ')}"
    # Without the ids: they are random, and one can hold "4242" by chance.
    assert_no_match(/oldapp|Lisa|Chloe|pm_|cus_|4242/i, words.remove(*ids))
  end

  test "it writes nothing" do
    before = [ PaymentCard.count, V1Import.count, User.maximum(:updated_at) ]
    count
    assert_equal before, [ PaymentCard.count, V1Import.count, User.maximum(:updated_at) ]
  end
end
