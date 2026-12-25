require "test_helper"
require "support/v1_database"

# The saved cards from Airwallex's list, on the made-up v1 (test/support/v1/cards.rb) after its import. The list here
# is made up, with the headings of Airwallex's documentation and the country HiCoach asks for.
class Import::V1::CardsTest < ActiveJob::TestCase
  include V1Database::Connected

  Cards = Import::V1::Cards
  NOW = Time.utc(2027, 3, 1, 4)
  HEADING = "Airwallex consent ID,Airwallex customer ID,Airwallex payment method ID,External Card ID,External customer ID," \
            "Migration failure reason,Migration finish time,Is verified,Card issuing country".freeze

  def setup
    travel_to(NOW) { Import::V1::Run.call(write: true) }
  end

  # An id with Airwallex's shape, the same each time: id(:cst, :lisa).
  def id(kind, name) = "#{kind}_#{Digest::MD5.hexdigest(name.to_s).first(20)}"

  # A row for a made-up card, as Airwallex would give it back.
  def row(name, person: name, consent: id(:cst, name), customer: id(:cus, person), card: "pm_#{name}", stripe: "cus_#{person}", failure: "NULL", verified: "TRUE", country: "SG")
    [ consent, customer, id(:mtd, name), card, stripe, failure, "2027-02-20T03:00:00Z", verified, country ].join(",")
  end

  def list(*rows, heading: HEADING) = [ heading, *rows ].map { "#{_1}\r\n" }.join

  # Reads the list on a server where Airwallex knows its cards and lets HiCoach charge them, unless `said` has something
  # else for one: { its consent => what is different, or an error }.
  def read_list(*rows, write: true, heading: HEADING, said: {})
    with_payments do |fake|
      @asked = []
      known = rows.to_h { |line| line.split(",").then { |consent, customer, _, card| [ consent, answer(consent, customer, card, said[consent]) ] } }
      fake.define_singleton_method(:consent) { |id| known.fetch(id) { raise Payments::Unavailable.new("no such consent", status: 404) }.call }
      travel_to(NOW) { Cards.call(list: list(*rows, heading:), write:) }
    end
  end

  def answer(consent, customer, card, different)
    lambda do
      @asked << [ consent, ApplicationRecord.connection.open_transactions, Import::V1::Quiet.on? ]
      raise different if different.is_a?(Exception)

      Payments::Consent.new(id: consent, status: "VERIFIED", customer_id: customer, next_triggered_by: "merchant", payment_method_id: "mtd_from_airwallex",
                            brand: "visa", last4: card == "pm_chloe" ? "5454" : "4242", expiry_month: 12, expiry_year: 2030, issuer_country: "SG", wallet: nil).with(**different.to_h)
    end
  end

  test "a verified Singapore card becomes the person's saved card, with v1's brand, digits and expiry" do
    result = read_list(row(:lisa), row(:chloe))

    assert_equal [ 2, 2, 0, {} ], [ result.rows, result.written, result.joined, result.skipped ]
    assert_equal id(:cus, :lisa), moved(:lisa).airwallex_customer_id
    card = moved(:lisa).payment_cards.sole
    assert_equal [ "active", id(:cst, :lisa), "mtd_from_airwallex", "Visa ending 4242", "12/30", "SG" ],
                 [ card.status, card.consent_id, card.payment_method_id, card.label, card.expiry_label, card.issuer_country ]
    assert_equal [ NOW, NOW ], [ card.created_at, card.updated_at ], "the time it was moved, not 8 hours later"
    assert card.valid?
    assert_equal "Mastercard ending 5454", moved(:chloe).payment_cards.sole.label
    assert_equal card.id, V1Import.find_by!(v1_table: "payment_methods", v1_id: V1Database.id("card-lisa")).v2_id
  end

  test "a dry run counts the same and writes nothing" do
    dry = read_list(row(:lisa), row(:chloe), write: false)

    assert_equal [ 0, nil ], [ PaymentCard.where(consent_id: [ id(:cst, :lisa), id(:cst, :chloe) ]).count, moved(:lisa).airwallex_customer_id ]
    assert_match(/dry run. Nothing was written/, dry.to_s)
    assert_match(/2 with a card, 2 still without one/, dry.to_s)
    assert_equal dry.written, read_list(row(:lisa), row(:chloe)).written
  end

  test "a later list can be read on top of the first" do
    read_list(row(:lisa))
    before = moved(:lisa).payment_cards.sole.attributes

    result = read_list(row(:lisa), row(:chloe))
    assert_equal [ 1, 1, {} ], [ result.written, result.joined, result.skipped ]
    assert_equal before, moved(:lisa).payment_cards.sole.attributes
    assert_equal id(:cst, :chloe), moved(:chloe).payment_cards.sole.consent_id
  end

  test "every card that doesn't move is counted under its reason" do
    { row(:lisa, consent: "") => "ids_missing",
      row(:lisa, failure: "Verification failed") => "refused_by_airwallex",
      row(:lisa, verified: "FALSE") => "refused_by_airwallex",
      row(:lisa, verified: "") => "refused_by_airwallex",
      row(:lisa, country: "") => "country_not_given",
      row(:lisa, country: "MY") => "not_issued_in_singapore",
      row(:lisa, card: "pm_unknown") => "card_not_in_v1",
      row(:nora) => "switched_off_in_v1",
      row(:lisa_other, person: :lisa) => "not_the_default_card",
      row(:chloe_old, person: :chloe) => "not_the_default_card",
      row(:maya) => "not_the_default_card",
      row(:lisa, stripe: "cus_chloe") => "customer_not_the_same",
      row(:ben) => "customer_not_the_same",
      row(:closed) => "login_not_moved" }.each do |line, reason|
      result = read_list(line)
      assert_equal({ reason => 1 }, result.skipped, line)
      assert_equal 0, result.written
    end
    assert_empty PaymentCard.where("consent_id LIKE 'cst_%' AND user_id IN (?)", %i[lisa chloe nora maya ben].map { moved(_1).id })
  end

  test "a card the person saved in v2 stands, also one they replaced or lost" do
    lisa = moved(:lisa)
    lisa.update!(airwallex_customer_id: "aw_own")
    own = lisa.payment_cards.create!(consent_id: "cst_own", last4: "9999", expiry_month: 1, expiry_year: 2031)

    %w[active disabled].each do |status|
      own.update!(status:)
      assert_equal({ "has_a_card_in_v2" => 1 }, read_list(row(:lisa)).skipped)
    end
    assert_equal [ "aw_own", [ "cst_own" ] ], [ lisa.reload.airwallex_customer_id, lisa.payment_cards.pluck(:consent_id) ]
  end

  test "someone who opened Your card and saved none gets the customer their card belongs to" do
    moved(:lisa).update!(airwallex_customer_id: "aw_opened_the_form")
    read_list(row(:lisa))
    assert_equal [ id(:cus, :lisa), id(:cst, :lisa) ], [ moved(:lisa).airwallex_customer_id, moved(:lisa).payment_cards.sole.consent_id ]
  end

  test "one Airwallex customer never goes to two logins, and one person never gets two cards" do
    result = read_list(row(:lisa), row(:chloe, customer: id(:cus, :lisa)), row(:lisa))
    assert_equal [ 1, { "customer_of_another_login" => 1, "said_before" => 1 } ], [ result.written, result.skipped ]

    users(:priya).update!(airwallex_customer_id: id(:cus, :chloe))
    assert_equal({ "customer_of_another_login" => 1 }, read_list(row(:chloe)).skipped)
  end

  test "a login closed in v2 since the import gets no card" do
    moved(:lisa).update_columns(closed_at: NOW)
    assert_equal({ "login_closed_in_v2" => 1 }, read_list(row(:lisa)).skipped)
  end

  test "a card past its date in v1 doesn't move, so its owner is asked like anyone whose card didn't" do
    assert_equal [ 0, { "past_its_date_in_v1" => 1 } ], read_list(row(:tom)).then { [ _1.written, _1.skipped ] }
    assert_nil moved(:tom).airwallex_customer_id
  end

  test "one consent on two people's cards moves neither, in a dry run too, and nothing stops" do
    rows = [ row(:lisa), row(:chloe, consent: id(:cst, :lisa)) ]
    [ false, true ].each { |write| assert_equal [ 0, { "consent_on_two_cards" => 2 } ], read_list(*rows, write:).then { [ _1.written, _1.skipped ] } }
    assert_nil moved(:lisa).airwallex_customer_id
  end

  test "no SQL it sends has a reference, a last 4 or an expiry in it, which Postgres would log if it failed" do
    said = []
    ActiveSupport::Notifications.subscribed(->(*, payload) { said << payload[:sql] }, "sql.active_record") { read_list(row(:lisa), row(:chloe), row(:nora)) }

    assert(said.any? { _1.include?("INSERT INTO payment_cards") } && said.any? { _1.include?("UPDATE users SET airwallex_customer_id") })
    # Without the ids: they are random, and one can hold "4242" by chance.
    assert_empty said.map { _1.gsub(/\h{8}(-\h{4}){3}-\h{12}/, "") }.grep(/cst_|cus_|mtd_|pm_|4242|5454|2030/)
  end

  test "a card moves only when Airwallex itself says it is ready, whatever the list says" do
    lisa = moved(:lisa)
    { { expiry_month: 1, expiry_year: 2027 } => "airwallex_says_expired", { next_triggered_by: "customer" } => "airwallex_wont_let_us_charge",
      { status: "DISABLED" } => "airwallex_wont_let_us_charge", { expiry_month: 1, expiry_year: 2027, next_triggered_by: "customer" } => "airwallex_wont_let_us_charge",
      { customer_id: "cus_someone_else" } => "airwallex_has_another_customer", { last4: "9999" } => "airwallex_has_other_digits",
      { issuer_country: "MY" } => "airwallex_says_another_country", { expiry_month: 0 } => "airwallex_not_ready",
      Payments::Unavailable.new("no", status: 404) => "airwallex_doesnt_know_it" }.each do |different, reason|
      [ false, true ].each do |write|
        result = read_list(row(:lisa), row(:chloe), write:, said: { id(:cst, :lisa) => different })
        assert_equal 1, result.skipped[reason], "#{different}: #{result}"
      end
      assert_equal [ nil, 0 ], [ lisa.reload.airwallex_customer_id, lisa.payment_cards.count ]
    end
    assert_equal 1, moved(:chloe).payment_cards.count
  end

  test "only cards that would be written are asked about, with no transaction open and nothing locked" do
    outside = ApplicationRecord.connection.open_transactions
    read_list(row(:lisa), row(:nora), row(:chloe, country: "MY"), row(:tom))
    assert_equal [ [ id(:cst, :lisa), outside, false ] ], @asked

    read_list(row(:lisa))
    assert_empty @asked
  end

  test "when Airwallex goes down half way, a second run moves the rest" do
    first = read_list(row(:lisa), row(:chloe), said: { id(:cst, :chloe) => Payments::Unavailable.new("down") })
    assert_equal [ 1, { "airwallex_not_asked" => 1 } ], [ first.written, first.skipped ]
    assert_nil moved(:chloe).airwallex_customer_id

    second = read_list(row(:lisa), row(:chloe))
    assert_equal [ 1, 1, {} ], [ second.written, second.joined, second.skipped ]
    assert_equal id(:cst, :chloe), moved(:chloe).payment_cards.sole.consent_id
  end

  test "when Airwallex can't be asked at all, or there are no keys for it, nothing is written" do
    down = Payments::Unavailable.new("down")
    error = assert_raises(Import::V1::CardsLookup::NoAirwallex) { read_list(row(:lisa), row(:chloe), said: { id(:cst, :lisa) => down, id(:cst, :chloe) => down }) }
    assert_match "nothing was written", error.message
    assert_raises(Import::V1::CardsLookup::NoAirwallex) { travel_to(NOW) { Cards.call(list: list(row(:lisa)), write: true) } }
    assert_nil moved(:lisa).airwallex_customer_id

    dry = travel_to(NOW) { Cards.call(list: list(row(:lisa)), write: false) }
    assert_equal 1, dry.written
    assert_match "Airwallex wasn't asked", dry.to_s
  end

  test "it stops asking after three cards in a row without an answer" do
    rows = [ row(:lisa), *(1..5).map { row(:chloe, consent: id(:cst, "chloe#{_1}")) } ].map { _1.split(",") }.map { { consent: _1[0], customer: _1[1] } }
    asked = []
    with_payments do |fake|
      fake.define_singleton_method(:consent) { |id| asked << id; asked.one? ? raise(Payments::Unavailable.new("no", status: 404)) : raise(Payments::Unavailable, "down") }
      answers = Cards.send(:ask, rows)
      assert_equal [ 4, 6, 5 ], [ asked.size, answers.size, answers.values.count(&:not_asked?) ]
    end
  end

  test "someone whose card Airwallex stopped is asked for one each day, like anyone whose card didn't move" do
    lisa = moved(:lisa)
    lesson = create_confirmed(learner: :sarah_koh, starts_at: NOW + 75.hours, ends_at: NOW + 76.hours)
    lesson.update!(learner: Learner.find_by!(user: lisa), payer: lisa)
    result = read_list(row(:lisa), said: { id(:cst, :lisa) => { expiry_month: 1, expiry_year: 2027, next_triggered_by: "customer" } })
    assert_equal({ "airwallex_wont_let_us_charge" => 1 }, result.skipped)
    assert_includes result.to_s, lisa.id

    with_payments { [ 1.hour, 22.hours, 46.hours ].each { |later| travel_to(NOW + later) { CardHoldsJob.perform_now } } }
    assert_equal [ "confirmed", 3 ], [ lesson.reload.status, Notification.where(kind: "lesson_card_missing", user: lisa).count ]
  end

  test "an id with another shape is left out, and one cut short is for Airwallex to know or not" do
    long = id(:cst, :lisa)
    cut = read_list(row(:lisa, consent: long.first(12)), said: { long.first(12) => Payments::Unavailable.new("no", status: 404) })
    assert_equal({ "airwallex_doesnt_know_it" => 1 }, cut.skipped)
    # The list cut the customer short; Airwallex has the whole one.
    cut = read_list(row(:lisa, customer: id(:cus, :lisa).chop), said: { long => { customer_id: id(:cus, :lisa) } })
    assert_equal({ "airwallex_has_another_customer" => 1 }, cut.skipped)

    { long.sub("cst_", "") => :consent, "#{long[0, 9]} #{long[10..]}" => :consent, "#{long}\u200B" => :consent, "#{id(:cus, :lisa)}\u00A0" => :customer }.each do |wrong, kind|
      result = read_list(row(:lisa, kind => wrong), row(:ben), row(:closed))
      assert_equal 1, result.skipped["ids_not_as_expected"], wrong.inspect
      assert_nil moved(:lisa).airwallex_customer_id
    end
    assert_equal 1, read_list(row(:lisa), row(:ben), row(:closed)).written
  end

  test "a card the list says two things about is left out, whether in two columns or in two rows" do
    [ [ "Is verified", "FALSE" ], [ "issuer_country_code", "MY" ], [ "Issuing country", "" ] ].each do |title, value|
      result = read_list("#{row(:lisa)},#{value}", "#{row(:chloe)},#{title == 'Is verified' ? 'TRUE' : 'SG'}", heading: "#{HEADING},#{title}", write: false)
      assert_equal [ 1, { "list_disagrees" => 1 } ], [ result.written, result.skipped ], title
    end

    { country: "MY", verified: "FALSE", failure: "Declined", consent: id(:cst, :other), customer: id(:cus, :other) }.each do |what, value|
      result = read_list(row(:lisa), row(:chloe), row(:lisa, what => value), write: false)
      assert_equal [ 1, { "list_disagrees" => 2 } ], [ result.written, result.skipped ], what
    end
  end

  test "a list that isn't as expected is refused whole, and the words hold nothing from a row" do
    { list(row(:lisa).delete_suffix(",SG"), heading: HEADING.delete_suffix(",Card issuing country")) => 'no column called "card issuing country"',
      list(row(:lisa)).chomp => "The last line doesn't end",
      list(row(:lisa), "cst_x,aw_x") => "Line 3 has 2 columns",
      list(%(cst_x,"aw_x,1,2,3,4,5,6,7)) => "Line 2 can't be read",
      "" => "The list is empty",
      "\xFF\xFE\x00".b => "isn't plain text" }.each do |text, words|
      error = assert_raises(Cards::BadList, words) { Cards.call(list: text, write: true) }
      assert_includes error.message, words
      assert_no_match(/cst_|aw_/, error.message)
    end
    assert_nil moved(:lisa).airwallex_customer_id
  end

  test "quotes, a byte order mark and other words for the headings are read" do
    text = "\uFEFF" + list(row(:lisa).split(",").map { %("#{_1}") }.join(","), row(:chloe, failure: %("Declined, ""do not honour""")),
                           heading: HEADING.sub("Card issuing country", "issuer_country_code").upcase)
    result = travel_to(NOW) { Cards.call(list: text, write: false) }
    assert_equal [ 1, { "refused_by_airwallex" => 1 } ], [ result.written, result.skipped ]
  end

  test "what it prints is counts and v2 ids" do
    words = read_list(row(:lisa), row(:chloe, country: "MY")).to_s
    assert_includes words, moved(:chloe).id
    # Without the ids, everybody's: they are random, and can hold "4242" by chance.
    assert_no_match(/oldapp|Lisa|Chloe|pm_|cst_|aw_|cus_|4242/, words.gsub(/\h{8}(-\h{4}){3}-\h{12}/, ""))
  end

  test "it writes nothing where there is no import, nor in a rehearsal's database" do
    refused = Import::V1::ContactScrub::Refused
    Import::V1::ContactScrub.stub(:check_plain_import!, -> { raise refused, "a rehearsal" }) do
      assert_raises(refused) { read_list(row(:lisa)) }
      assert_equal 1, read_list(row(:lisa), write: false).written
    end
    ENV["HICOACH_REHEARSAL_DATABASE"] = "a_name_without_the_word"
    assert_raises(refused) { read_list(row(:lisa)) }
    assert_equal 1, read_list(row(:lisa), write: false).written
    assert_nil moved(:lisa).airwallex_customer_id
    ENV.delete("HICOACH_REHEARSAL_DATABASE")

    V1Import.delete_all
    assert_raises(Cards::NothingImported) { read_list(row(:lisa)) }
  ensure
    ENV.delete("HICOACH_REHEARSAL_DATABASE")
  end

  test "a moved person whose card moved is asked for nothing, and their lesson is held on that card" do
    lisa, tom = moved(:lisa), moved(:tom)
    booked = { lisa => NOW + 75.hours, tom => NOW + 77.hours }.to_h do |person, starts_at|
      lesson = create_confirmed(learner: :sarah_koh, starts_at:, ends_at: starts_at + 1.hour)
      lesson.update!(learner: Learner.find_by!(user: person), payer: person)
      [ person, lesson ]
    end
    read_list(row(:lisa), row(:tom)) # Tom's card is past its date

    with_payments do
      travel_to(NOW + 1.hour) { CardHoldsJob.perform_now }
    end
    payment = CardPayment.find_by!(lesson: booked[lisa])
    assert_equal [ "held", id(:cst, :lisa) ], [ payment.status, payment.payment_card.consent_id ]
    asked = Notification.where(kind: "lesson_card_missing")
    assert_empty asked.where(user: User.joins(:payment_cards).merge(PaymentCard.active))
    assert lisa.usable_card
    assert_equal [ booked[tom] ], asked.where(user: tom).map(&:lesson)
    assert_nil Payments::CardGrace.missing_ids([ booked[lisa].reload ], now: NOW + 1.hour).first
  end
end
