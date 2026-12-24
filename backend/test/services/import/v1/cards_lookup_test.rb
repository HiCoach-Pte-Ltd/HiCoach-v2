require "test_helper"

# Airwallex's list looked up at its stand-in: what is right and wrong, in counts, before the night.
class Import::V1::CardsLookupTest < ActiveSupport::TestCase
  HEADING = "Airwallex consent ID,Airwallex customer ID,Airwallex payment method ID,External Card ID,External customer ID," \
            "Migration failure reason,Is verified,Card issuing country".freeze
  CUSTOMER = "cus_made0up0one".freeze

  # A card Airwallex has, and its row in the list.
  def card(fake, customer: CUSTOMER, country: "SG", **card)
    consent = fake.complete_setup(fake.card_setup(customer).intent_id, **card)
    row(consent, country:)
  end

  def row(consent, country: "SG") = "#{consent},#{CUSTOMER},,pm_#{consent},cus_old,NULL,TRUE,#{country}"

  def lookup(*rows)
    list = [ HEADING, *rows ].map { "#{_1}\n" }.join
    Import::V1::CardsLookup.call(list:, today: Date.new(2027, 3, 1))
  end

  # The number printed beside these words.
  def number(words, line) = words[/^\s*#{Regexp.escape(line)}[^:]*: (\d+)/, 1].to_i

  test "it counts what Airwallex says of each card, and only asks" do
    with_payments do |fake|
      rows = [ card(fake), card(fake, customer: "cus_someone_else"), card(fake, status: "PENDING_VERIFICATION"), card(fake, next_triggered_by: "customer"),
               card(fake, expiry_month: 2, expiry_year: 2027), card(fake, issuer_country: "MY"), card(fake, country: "MY"),
               card(fake, issuer_country: nil), row("cst_test_999"), row("cst_t") ]
      words = lookup(*rows)

      { "rows in the list" => 10, "rows with an id missing or not as expected" => 1, "cards asked about" => 9, "found at Airwallex" => 8, "not found there" => 1,
        "belong to the customer" => 7, "may be charged" => 6, "expired" => 1, "Airwallex gives no country" => 1, "Airwallex gives another country" => 2,
        "not issued in Singapore" => 2, "Airwallex couldn't be asked" => 0, "ready" => 2 }.each { |line, count| assert_equal count, number(words, line), "#{line}\n#{words}" }
      assert_no_match(/cst_|cus_|mtd_|pm_|4242/, words)
      assert_empty fake.disabled
    end
  end

  test "a card Airwallex can't be asked about isn't called missing" do
    with_payments do |fake|
      row = card(fake)
      fake.down = true
      assert_equal [ 1, 0 ], [ number(lookup(row), "Airwallex couldn't be asked"), number(lookup(row), "not found there") ]
    end
  end

  test "without Airwallex keys there is nobody to ask" do
    assert_raises(Import::V1::CardsLookup::NoAirwallex) { lookup }
  end
end
